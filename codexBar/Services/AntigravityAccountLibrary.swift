import Foundation

nonisolated enum AntigravityAccountImportError: LocalizedError, Equatable {
    case invalidExport, loginInProgress

    var errorDescription: String? {
        switch self {
        case .invalidExport:
            L.zh ? "请选择包含有效 Antigravity 账号的 JSON 文件。" : "Choose a JSON file containing valid Antigravity accounts."
        case .loginInProgress:
            L.zh ? "请在本次登录或切换结束后再导入。" : "Wait for the current sign-in or account switch to finish before importing."
        }
    }
}

@MainActor
final class AntigravityAccountLibrary {
    private struct WrappedExport: Decodable {
        let accounts: [ExportEntry]
    }

    private struct ExportCredentials: Decodable {
        let email: String?
        let refreshToken: String?
        let accessToken: String?
        let idToken: String?
        let projectId: String?
        let expiresAt: String?

        enum CodingKeys: String, CodingKey {
            case email
            case refreshToken = "refresh_token"
            case accessToken = "access_token"
            case idToken = "id_token"
            case projectId = "project_id"
            case expiresAt = "expires_at"
        }
    }

    private struct ExportEntry: Decodable {
        let identity: AntigravityLoginIdentity
        let refreshToken: String
        let accessToken: String
        let idToken: String
        let projectId: String?
        let expiresAt: Date?
        let quota: AntigravityQuota?

        enum CodingKeys: String, CodingKey {
            case email, quota, credentials
            case refreshToken = "refresh_token"
            case accessToken = "access_token"
            case idToken = "id_token"
            case projectId = "project_id"
            case expiresAt = "expires_at"
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            let nested = try? fields.decodeIfPresent(ExportCredentials.self, forKey: .credentials)
            let rawEmail = (try? fields.decodeIfPresent(String.self, forKey: .email)) ?? nested?.email ?? ""
            let rawRefresh = ((try? fields.decodeIfPresent(String.self, forKey: .refreshToken)) ?? nested?.refreshToken ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let identity = AntigravityLoginIdentity(rawEmail), !rawRefresh.isEmpty else {
                throw AntigravityAccountImportError.invalidExport
            }
            self.identity = identity
            self.refreshToken = rawRefresh
            self.accessToken = (try? fields.decodeIfPresent(String.self, forKey: .accessToken)) ?? nested?.accessToken ?? ""
            self.idToken = (try? fields.decodeIfPresent(String.self, forKey: .idToken)) ?? nested?.idToken ?? ""
            self.projectId = (try? fields.decodeIfPresent(String.self, forKey: .projectId)) ?? nested?.projectId
            let rawExpiry = (try? fields.decodeIfPresent(String.self, forKey: .expiresAt)) ?? nested?.expiresAt
            self.expiresAt = rawExpiry.flatMap { try? Date($0, strategy: .iso8601) }
            self.quota = try? fields.decode(AntigravityQuota.self, forKey: .quota)
        }
    }

    private(set) var entries: [AntigravityAccount]
    private let file: URL?
    private let credentialsStore: AntigravityCredentialStore

    init(file: URL? = AntigravityAccountLibrary.defaultFile, credentials: AntigravityCredentialStore? = nil) {
        self.file = file
        if let credentials {
            self.credentialsStore = credentials
        } else if let file {
            let credentialURL = (file == Self.defaultFile)
                ? AntigravityCredentialStore.defaultFile
                : file.deletingLastPathComponent().appendingPathComponent("antigravity-credentials.json")
            self.credentialsStore = AntigravityCredentialStore(file: credentialURL)
        } else {
            self.credentialsStore = AntigravityCredentialStore(file: nil)
        }

        if let file, let data = try? Data(contentsOf: file), let values = try? JSONDecoder().decode([AntigravityAccount].self, from: data) {
            var seen = Set<String>()
            entries = values.filter { AntigravityLoginIdentity($0.identity.email) == $0.identity && seen.insert($0.identity.email).inserted }
        } else {
            entries = []
        }
    }

    nonisolated static var defaultFile: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("codexAppBar/antigravity-accounts.json")
    }

    func credentials(for identity: AntigravityLoginIdentity) -> AntigravityCredentials? {
        credentialsStore.credentials(for: identity)
    }

    func hasCredentials(for identity: AntigravityLoginIdentity) -> Bool {
        credentialsStore.hasCredentials(for: identity)
    }

    func isTokenExpired(for identity: AntigravityLoginIdentity) -> Bool {
        credentialsStore.isTokenExpired(for: identity)
    }

    func updateAccessToken(_ accessToken: String, expiresAt: Date?, projectId: String?,
                           for identity: AntigravityLoginIdentity) throws {
        try credentialsStore.updateAccessToken(accessToken, expiresAt: expiresAt, projectId: projectId, for: identity)
    }

    func markTokenExpired(for identity: AntigravityLoginIdentity) throws {
        try credentialsStore.markExpired(for: identity)
    }

    func remember(_ identity: AntigravityLoginIdentity, at date: Date) throws {
        var updated = entries
        if let index = updated.firstIndex(where: { $0.identity == identity }) {
            if date.timeIntervalSince(updated[index].lastSeen) < 60 { return }
            updated[index].lastSeen = date
        } else {
            updated.append(.init(identity: identity, lastSeen: date, quota: nil))
        }
        try save(updated)
    }

    func commitOAuthAccount(_ tokens: AntigravityOAuthTokens, replacing expected: AntigravityLoginIdentity? = nil,
                            at date: Date) throws -> AntigravityLoginIdentity {
        guard let identity = AntigravityLoginIdentity(tokens.email) else {
            throw AntigravityOAuthError.emailUnavailable
        }
        if let expected, expected != identity {
            throw AntigravityOAuthError.accountMismatch(expected: expected.email, actual: identity.email)
        }
        try credentialsStore.upsert(
            AntigravityCredentials(
                email: identity.email,
                accessToken: tokens.accessToken,
                refreshToken: tokens.refreshToken,
                idToken: tokens.idToken,
                accessTokenExpiresAt: tokens.expiresAt,
                projectId: nil,
                tokenExpired: false
            ),
            preserveExistingAccessWhenEmpty: false
        )
        var updated = entries
        if let index = updated.firstIndex(where: { $0.identity == identity }) {
            updated[index].lastSeen = date
        } else {
            updated.append(.init(identity: identity, lastSeen: date, quota: nil))
        }
        try save(updated)
        return identity
    }

    func importAccounts(_ data: Data, at date: Date) throws -> Int {
        let exported: [ExportEntry]
        if let rows = try? JSONDecoder().decode([ExportEntry].self, from: data), !rows.isEmpty {
            exported = rows
        } else if let wrapped = try? JSONDecoder().decode(WrappedExport.self, from: data), !wrapped.accounts.isEmpty {
            exported = wrapped.accounts
        } else {
            throw AntigravityAccountImportError.invalidExport
        }
        var updated = entries
        var indices = Dictionary(uniqueKeysWithValues: updated.indices.map { (updated[$0].identity, $0) })
        for row in exported {
            try credentialsStore.upsert(
                AntigravityCredentials(
                    email: row.identity.email,
                    accessToken: row.accessToken,
                    refreshToken: row.refreshToken,
                    idToken: row.idToken,
                    accessTokenExpiresAt: row.expiresAt,
                    projectId: row.projectId,
                    tokenExpired: false
                ),
                preserveExistingAccessWhenEmpty: true
            )
            let index = indices[row.identity] ?? updated.count
            if index == updated.count {
                indices[row.identity] = index
                updated.append(AntigravityAccount(identity: row.identity, lastSeen: date, quota: nil))
            }
            if var quota = row.quota, let sampled = quota.observedAt, sampled <= date {
                quota.source = .imported
                updated[index].apply(quota)
            }
        }
        let added = updated.count - entries.count
        if updated != entries { try save(updated) }
        return added
    }

    func setQuota(_ quota: AntigravityQuota, for identity: AntigravityLoginIdentity) throws {
        guard let index = entries.firstIndex(where: { $0.identity == identity }) else { return }
        var updated = entries
        updated[index].apply(quota)
        if updated != entries { try save(updated) }
    }

    func forget(_ identity: AntigravityLoginIdentity) throws {
        try credentialsStore.remove(for: identity)
        try save(entries.filter { $0.identity != identity })
    }

    private func save(_ updated: [AntigravityAccount]) throws {
        if let file {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(updated).write(to: file, options: .atomic)
        }
        entries = updated
    }
}

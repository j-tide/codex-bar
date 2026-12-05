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
        let expiresAt: Date?

        enum CodingKeys: String, CodingKey {
            case email
            case refreshTokenSnake = "refresh_token"
            case refreshTokenCamel = "refreshToken"
            case accessTokenSnake = "access_token"
            case accessTokenCamel = "accessToken"
            case idTokenSnake = "id_token"
            case idTokenCamel = "idToken"
            case projectIdSnake = "project_id"
            case projectIdCamel = "projectId"
            case expiresAtSnake = "expires_at"
            case expiresAtCamel = "expiresAt"
            case expiryTimestampSnake = "expiry_timestamp"
            case expiryTimestampCamel = "expiryTimestamp"
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            email = try? fields.decodeIfPresent(String.self, forKey: .email)
            refreshToken = AntigravityAccountLibrary.decodeString(fields, keys: [.refreshTokenSnake, .refreshTokenCamel])
            accessToken = AntigravityAccountLibrary.decodeString(fields, keys: [.accessTokenSnake, .accessTokenCamel])
            idToken = AntigravityAccountLibrary.decodeString(fields, keys: [.idTokenSnake, .idTokenCamel])
            projectId = AntigravityAccountLibrary.decodeString(fields, keys: [.projectIdSnake, .projectIdCamel])
            expiresAt = AntigravityAccountLibrary.decodeExpiry(
                fields,
                keys: [.expiresAtSnake, .expiresAtCamel, .expiryTimestampSnake, .expiryTimestampCamel]
            )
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
            case email, quota, credentials, token
            case refreshTokenSnake = "refresh_token"
            case refreshTokenCamel = "refreshToken"
            case accessTokenSnake = "access_token"
            case accessTokenCamel = "accessToken"
            case idTokenSnake = "id_token"
            case idTokenCamel = "idToken"
            case projectIdSnake = "project_id"
            case projectIdCamel = "projectId"
            case expiresAtSnake = "expires_at"
            case expiresAtCamel = "expiresAt"
            case expiryTimestampSnake = "expiry_timestamp"
            case expiryTimestampCamel = "expiryTimestamp"
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            let nested = (try? fields.decodeIfPresent(ExportCredentials.self, forKey: .credentials))
                ?? (try? fields.decodeIfPresent(ExportCredentials.self, forKey: .token))
            let rawEmail = (try? fields.decodeIfPresent(String.self, forKey: .email)) ?? nested?.email ?? ""
            let rawRefresh = (AntigravityAccountLibrary.decodeString(fields, keys: [.refreshTokenSnake, .refreshTokenCamel])
                ?? nested?.refreshToken ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let identity = AntigravityLoginIdentity(rawEmail), !rawRefresh.isEmpty else {
                throw AntigravityAccountImportError.invalidExport
            }
            self.identity = identity
            self.refreshToken = rawRefresh
            self.accessToken = AntigravityAccountLibrary.decodeString(fields, keys: [.accessTokenSnake, .accessTokenCamel])
                ?? nested?.accessToken ?? ""
            self.idToken = AntigravityAccountLibrary.decodeString(fields, keys: [.idTokenSnake, .idTokenCamel])
                ?? nested?.idToken ?? ""
            self.projectId = AntigravityAccountLibrary.decodeString(fields, keys: [.projectIdSnake, .projectIdCamel])
                ?? nested?.projectId
            self.expiresAt = AntigravityAccountLibrary.decodeExpiry(
                fields,
                keys: [.expiresAtSnake, .expiresAtCamel, .expiryTimestampSnake, .expiryTimestampCamel]
            ) ?? nested?.expiresAt
            self.quota = try? fields.decode(AntigravityQuota.self, forKey: .quota)
        }
    }

    private static func decodeString<K: CodingKey>(_ container: KeyedDecodingContainer<K>, keys: [K]) -> String? {
        for key in keys {
            if let value = try? container.decodeIfPresent(String.self, forKey: key) {
                return value
            }
        }
        return nil
    }

    private static func decodeExpiry<K: CodingKey>(_ container: KeyedDecodingContainer<K>, keys: [K]) -> Date? {
        for key in keys {
            if let text = try? container.decodeIfPresent(String.self, forKey: key),
               let parsed = try? Date(text, strategy: .iso8601) {
                return parsed
            }
            if let epoch = try? container.decodeIfPresent(Double.self, forKey: key), epoch > 0 {
                return Date(timeIntervalSince1970: epoch >= 1_000_000_000_000 ? epoch / 1000 : epoch)
            }
        }
        return nil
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
        let payload = data.starts(with: [0xEF, 0xBB, 0xBF]) ? Data(data.dropFirst(3)) : data
        let exported: [ExportEntry]
        if let rows = try? JSONDecoder().decode([ExportEntry].self, from: payload), !rows.isEmpty {
            exported = rows
        } else if let wrapped = try? JSONDecoder().decode(WrappedExport.self, from: payload), !wrapped.accounts.isEmpty {
            exported = wrapped.accounts
        } else if let single = try? JSONDecoder().decode(ExportEntry.self, from: payload) {
            exported = [single]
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

    func setSubscriptionValidThrough(_ date: Date?, for identity: AntigravityLoginIdentity) throws {
        guard let index = entries.firstIndex(where: { $0.identity == identity }) else { return }
        let components = date.map { Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: $0) }
        guard entries[index].subscriptionValidThrough != components else { return }
        var updated = entries
        updated[index].subscriptionValidThrough = components
        try save(updated)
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

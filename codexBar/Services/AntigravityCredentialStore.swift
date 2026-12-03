import Foundation

nonisolated struct AntigravityCredentials: Codable, Equatable, Sendable {
    let email: String
    var accessToken: String
    var refreshToken: String
    var idToken: String
    var accessTokenExpiresAt: Date?
    var projectId: String?
    var tokenExpired: Bool

    var hasRefreshToken: Bool {
        !refreshToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func isAccessTokenUsable(at now: Date = Date()) -> Bool {
        guard !accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard let expiresAt = accessTokenExpiresAt else { return true }
        return expiresAt.timeIntervalSince(now) > 300
    }
}

@MainActor
final class AntigravityCredentialStore {
    private var entries: [String: AntigravityCredentials] = [:]
    private let file: URL?

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    nonisolated static var defaultFile: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("codexAppBar/antigravity-credentials.json")
    }

    init(file: URL? = AntigravityCredentialStore.defaultFile) {
        self.file = file
        guard let file, let data = try? Data(contentsOf: file),
              let values = try? Self.decoder.decode([AntigravityCredentials].self, from: data) else {
            return
        }
        var loaded: [String: AntigravityCredentials] = [:]
        for value in values {
            guard let normalized = AntigravityLoginIdentity(value.email) else { continue }
            var normalizedEntry = value
            if normalizedEntry.email != normalized.email {
                normalizedEntry = AntigravityCredentials(
                    email: normalized.email,
                    accessToken: value.accessToken,
                    refreshToken: value.refreshToken,
                    idToken: value.idToken,
                    accessTokenExpiresAt: value.accessTokenExpiresAt,
                    projectId: value.projectId,
                    tokenExpired: value.tokenExpired
                )
            }
            loaded[normalized.email] = normalizedEntry
        }
        entries = loaded
    }

    func credentials(for identity: AntigravityLoginIdentity) -> AntigravityCredentials? {
        entries[identity.email]
    }

    func hasCredentials(for identity: AntigravityLoginIdentity) -> Bool {
        entries[identity.email]?.hasRefreshToken == true
    }

    func isTokenExpired(for identity: AntigravityLoginIdentity) -> Bool {
        entries[identity.email]?.tokenExpired == true
    }

    func upsert(_ incoming: AntigravityCredentials, preserveExistingAccessWhenEmpty: Bool = false) throws {
        guard let identity = AntigravityLoginIdentity(incoming.email) else {
            throw AntigravityOAuthError.emailUnavailable
        }
        var updated = entries
        let existing = updated[identity.email]
        let accessToken = (preserveExistingAccessWhenEmpty && incoming.accessToken.isEmpty)
            ? (existing?.accessToken ?? "")
            : incoming.accessToken
        let idToken = (preserveExistingAccessWhenEmpty && incoming.idToken.isEmpty)
            ? (existing?.idToken ?? "")
            : incoming.idToken
        let expiresAt = (preserveExistingAccessWhenEmpty && incoming.accessTokenExpiresAt == nil)
            ? existing?.accessTokenExpiresAt
            : incoming.accessTokenExpiresAt
        let projectId = incoming.projectId ?? existing?.projectId
        let refreshToken = incoming.refreshToken.isEmpty ? (existing?.refreshToken ?? "") : incoming.refreshToken
        updated[identity.email] = AntigravityCredentials(
            email: identity.email,
            accessToken: accessToken,
            refreshToken: refreshToken,
            idToken: idToken,
            accessTokenExpiresAt: expiresAt,
            projectId: projectId,
            tokenExpired: incoming.tokenExpired
        )
        try save(updated)
    }

    func updateAccessToken(_ accessToken: String, expiresAt: Date?, projectId: String?,
                           for identity: AntigravityLoginIdentity) throws {
        guard var current = entries[identity.email] else { return }
        current.accessToken = accessToken
        current.accessTokenExpiresAt = expiresAt
        if let projectId, !projectId.isEmpty {
            current.projectId = projectId
        }
        current.tokenExpired = false
        var updated = entries
        updated[identity.email] = current
        try save(updated)
    }

    func markExpired(for identity: AntigravityLoginIdentity) throws {
        guard var current = entries[identity.email], !current.tokenExpired else { return }
        current.tokenExpired = true
        var updated = entries
        updated[identity.email] = current
        try save(updated)
    }

    func remove(for identity: AntigravityLoginIdentity) throws {
        guard entries[identity.email] != nil else { return }
        var updated = entries
        updated.removeValue(forKey: identity.email)
        try save(updated)
    }

    private func save(_ updated: [String: AntigravityCredentials]) throws {
        let sorted = updated.values.sorted { $0.email < $1.email }
        if let file {
            let directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let data = try Self.encoder.encode(sorted)
            try data.write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        entries = updated
    }
}

import Foundation

nonisolated struct AntigravityAccount: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let email: String
    let name: String?
    let disabled: Bool?
    let banned: Bool?
    let validationBlocked: Bool?
    var quota: AntigravityQuota?

    enum CodingKeys: String, CodingKey {
        case id, email, name, disabled, banned, quota, validationBlocked = "validation_blocked"
    }

    var canSelect: Bool { disabled != true && banned != true && validationBlocked != true && quota?.isForbidden != true }
    var displayName: String { name.flatMap { $0.isEmpty ? nil : $0 } ?? email }
}

nonisolated struct AntigravityAccountDirectory: Codable, Equatable, Sendable {
    var accounts: [AntigravityAccount]
    let managerAccountID: String?
    enum CodingKeys: String, CodingKey { case accounts, managerAccountID = "current_account_id" }

    static func decode(_ data: Data) throws -> Self {
        let directory = try JSONDecoder().decode(Self.self, from: data)
        guard directory.accounts.allSatisfy({ !$0.id.isEmpty }),
              Set(directory.accounts.map(\.id)).count == directory.accounts.count else {
            throw AntigravityToolsError.invalidResponse
        }
        return directory
    }

    func account(_ id: String?) -> AntigravityAccount? {
        accounts.first { $0.id == id }
    }
}

extension AntigravityToolsClient {
    nonisolated func accounts() async throws -> AntigravityAccountDirectory {
        try AntigravityAccountDirectory.decode(await data(["accounts"]))
    }
}

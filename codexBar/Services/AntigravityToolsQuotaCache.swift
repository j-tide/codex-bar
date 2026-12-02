import Foundation

/// Matches locally saved identities to the quota projection in Antigravity Tools' on-disk cache.
actor AntigravityToolsQuotaCache {
    struct Snapshot: Sendable {
        var quotas: [AntigravityLoginIdentity: AntigravityQuota] = [:]
        var selectedAccount: AntigravityLoginIdentity?
    }

    private struct Index: Decodable {
        struct Entry: Decodable {
            let id: String
            let email: String
        }
        let accounts: [Entry]
        let currentAccountID: String?
        enum CodingKeys: String, CodingKey { case accounts, currentAccountID = "current_account_id" }
    }
    private struct Record: Decodable {
        let id: UUID
        let email: String
        let quota: AntigravityQuota?
    }

    private let root: URL

    init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".antigravity_tools")) {
        self.root = root.standardizedFileURL.resolvingSymlinksInPath()
    }

    func read(for saved: Set<AntigravityLoginIdentity>, at now: Date) -> Snapshot {
        var snapshot = Snapshot()
        guard !saved.isEmpty, let index = decode(Index.self, at: root.appendingPathComponent("accounts.json")) else { return snapshot }
        let selectedID = index.currentAccountID.flatMap(UUID.init(uuidString:))
        let candidates = index.accounts.compactMap { entry -> (AntigravityLoginIdentity, String)? in
            guard let identity = AntigravityLoginIdentity(entry.email), saved.contains(identity) else { return nil }
            return (identity, entry.id)
        }
        let directory = root.appendingPathComponent("accounts")
        for (identity, matches) in Dictionary(grouping: candidates, by: { $0.0 }) {
            guard matches.count == 1, let key = matches.first?.1, let id = UUID(uuidString: key),
                  key.lowercased() == id.uuidString.lowercased(),
                  let record = decode(Record.self, at: directory.appendingPathComponent(key + ".json")),
                  record.id == id, AntigravityLoginIdentity(record.email) == identity else { continue }
            if id == selectedID { snapshot.selectedAccount = identity }
            guard var quota = record.quota, let date = quota.observedAt, date <= now else { continue }
            quota.source = .toolsCache
            snapshot.quotas[identity] = quota
        }
        return snapshot
    }

    private func decode<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        guard url.resolvingSymlinksInPath().path == url.path,
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

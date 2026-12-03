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
    private struct ExportEntry: Decodable {
        let identity: AntigravityLoginIdentity
        let quota: AntigravityQuota?

        enum CodingKeys: String, CodingKey {
            case email, quota
            case refreshToken = "refresh_token"
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            guard let identity = AntigravityLoginIdentity(try fields.decode(String.self, forKey: .email)),
                  try !fields.decode(String.self, forKey: .refreshToken).isEmpty else {
                throw AntigravityAccountImportError.invalidExport
            }
            self.identity = identity
            quota = try? fields.decode(AntigravityQuota.self, forKey: .quota)
        }
    }

    private(set) var entries: [AntigravityAccount]
    private let file: URL?
    init(file: URL? = AntigravityAccountLibrary.defaultFile) {
        self.file = file
        if let file, let data = try? Data(contentsOf: file), let values = try? JSONDecoder().decode([AntigravityAccount].self, from: data) {
            var seen = Set<String>()
            entries = values.filter { AntigravityLoginIdentity($0.identity.email) == $0.identity && seen.insert($0.identity.email).inserted }
        } else { entries = [] }
    }

    nonisolated static var defaultFile: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("codexAppBar/antigravity-accounts.json")
    }

    func remember(_ identity: AntigravityLoginIdentity, at date: Date) throws {
        var updated = entries
        if let index = updated.firstIndex(where: { $0.identity == identity }) {
            if date.timeIntervalSince(updated[index].lastSeen) < 60 { return }
            updated[index].lastSeen = date
        } else { updated.append(.init(identity: identity, lastSeen: date, quota: nil)) }
        try save(updated)
    }

    func importAccounts(_ data: Data, at date: Date) throws -> Int {
        guard let exported = try? JSONDecoder().decode([ExportEntry].self, from: data), !exported.isEmpty else {
            throw AntigravityAccountImportError.invalidExport
        }
        var updated = entries
        var indices = Dictionary(uniqueKeysWithValues: updated.indices.map { (updated[$0].identity, $0) })
        for row in exported {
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

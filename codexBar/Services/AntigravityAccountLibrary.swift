import Foundation

nonisolated enum AntigravityAccountImportError: LocalizedError, Equatable {
    case invalidExport, loginInProgress

    var errorDescription: String? {
        switch self {
        case .invalidExport:
            L.zh ? "请选择包含有效账号的 Antigravity Tools 导出文件。" : "Choose an Antigravity Tools export containing valid accounts."
        case .loginInProgress:
            L.zh ? "请在本次登录或切换结束后再导入。" : "Wait for the current sign-in or account switch to finish before importing."
        }
    }
}

@MainActor
final class AntigravityAccountLibrary {
    private struct ToolsExportEntry: Decodable {
        let identity: AntigravityLoginIdentity

        enum CodingKeys: String, CodingKey {
            case email
            case refreshToken = "refresh_token"
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            guard let identity = AntigravityLoginIdentity(try fields.decode(String.self, forKey: .email)),
                  try !fields.decode(String.self, forKey: .refreshToken).isEmpty else {
                throw AntigravityAccountImportError.invalidExport
            }
            self.identity = identity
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

    func importToolsAccounts(_ data: Data, at date: Date) throws -> Int {
        guard let exported = try? JSONDecoder().decode([ToolsExportEntry].self, from: data), !exported.isEmpty else {
            throw AntigravityAccountImportError.invalidExport
        }
        var seen = Set(entries.map(\.identity))
        let added = exported.compactMap { row -> AntigravityAccount? in
            guard seen.insert(row.identity).inserted else { return nil }
            return AntigravityAccount(identity: row.identity, lastSeen: date, quota: nil)
        }
        if !added.isEmpty { try save(entries + added) }
        return added.count
    }

    func setQuota(_ quota: AntigravityQuota, for identity: AntigravityLoginIdentity) throws {
        try applyQuotas([identity: quota])
    }

    func applyQuotas(_ snapshots: [AntigravityLoginIdentity: AntigravityQuota]) throws {
        guard !snapshots.isEmpty else { return }
        var updated = entries
        for index in updated.indices {
            if let snapshot = snapshots[updated[index].identity] { updated[index].apply(snapshot) }
        }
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

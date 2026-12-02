import Foundation

@MainActor
final class AntigravityAccountLibrary {
    struct Entry: Codable, Equatable {
        let identity: AntigravityLoginIdentity
        var lastSeen: Date
        var quota: AntigravityQuota?
    }

    private(set) var entries: [Entry]
    private let file: URL?
    init(file: URL? = AntigravityAccountLibrary.defaultFile) {
        self.file = file
        if let file, let data = try? Data(contentsOf: file), let values = try? JSONDecoder().decode([Entry].self, from: data) {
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

    func setQuota(_ quota: AntigravityQuota, for identity: AntigravityLoginIdentity) throws {
        guard let index = entries.firstIndex(where: { $0.identity == identity }), entries[index].quota != quota else { return }
        var updated = entries
        updated[index].quota = quota
        try save(updated)
    }

    func forget(_ identity: AntigravityLoginIdentity) throws {
        try save(entries.filter { $0.identity != identity })
    }

    private func save(_ updated: [Entry]) throws {
        if let file {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(updated).write(to: file, options: .atomic)
        }
        entries = updated
    }
}

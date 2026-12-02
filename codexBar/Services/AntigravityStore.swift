import Combine
import Foundation

@MainActor
final class AntigravityStore: ObservableObject {
    static let shared = AntigravityStore()
    @Published private(set) var enabled: Bool
    @Published private(set) var port: Int
    @Published private(set) var directory: AntigravityAccountDirectory?
    @Published private(set) var fetchedAt: Date?
    @Published private(set) var connectionError: String?
    @Published private(set) var refreshing = false

    private let defaults: UserDefaults
    private let cacheURL: URL?
    private let readKey: (Int) throws -> String?
    private let saveKey: (String?, Int) throws -> Void
    private let list: (AntigravityToolsClient) async throws -> AntigravityAccountDirectory
    private var client: AntigravityToolsClient?
    private(set) var revision: UInt64 = 0
    private(set) var selectionRevision: UInt64 = 0
    private var readGeneration: UInt64 = 0
    private var lastLiveAccountID: String?
    private var lastLiveRead: Date?
    private var retryAfter: Date?
    private struct Cache: Codable { let date: Date; let port: Int; let directory: AntigravityAccountDirectory }

    init(defaults: UserDefaults = .standard,
         cacheURL: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("codexAppBar/antigravity-quota.json"),
         readKey: @escaping (Int) throws -> String? = { try AntigravityConnectionKey.read(port: $0) },
         saveKey: @escaping (String?, Int) throws -> Void = { try AntigravityConnectionKey.set($0, port: $1) },
         list: @escaping (AntigravityToolsClient) async throws -> AntigravityAccountDirectory = { try await $0.accounts() }) {
        self.defaults = defaults
        self.cacheURL = cacheURL
        self.readKey = readKey
        self.saveKey = saveKey
        self.list = list
        enabled = defaults.bool(forKey: "antigravity.enabled")
        port = defaults.object(forKey: "antigravity.port") as? Int ?? 8045
        if enabled, let cacheURL, let data = try? Data(contentsOf: cacheURL),
           let cache = try? JSONDecoder().decode(Cache.self, from: data), cache.port == port {
            fetchedAt = cache.date
            directory = cache.directory
        }
    }

    func connect(port newPort: Int, key: String) async throws {
        let proposed = try AntigravityToolsClient(port: newPort, key: key)
        revision &+= 1
        let attempt = revision
        refreshing = true
        defer { if attempt == revision { refreshing = false } }
        do {
            let catalog = try await list(proposed)
            guard attempt == revision else { throw CancellationError() }
            try saveKey(key, newPort)
            let oldPort = port
            client = proposed
            port = newPort
            enabled = true
            defaults.set(newPort, forKey: "antigravity.port")
            defaults.set(true, forKey: "antigravity.enabled")
            if oldPort != newPort { try? saveKey(nil, oldPort) }
            lastLiveRead = nil
            accept(catalog)
        } catch {
            if attempt == revision { connectionError = error.localizedDescription }
            throw error
        }
    }

    func disconnect() throws {
        try saveKey(nil, port)
        revision &+= 1
        enabled = false
        defaults.set(false, forKey: "antigravity.enabled")
        client = nil
        directory = nil
        fetchedAt = nil
        lastLiveRead = nil
        connectionError = nil
        retryAfter = nil
        refreshing = false
        if let cacheURL { try? FileManager.default.removeItem(at: cacheURL) }
    }

    func configuredClient() throws -> AntigravityToolsClient {
        guard enabled else { throw AntigravityToolsError.invalidConnection }
        if let client { return client }
        guard let key = try readKey(port) else { throw AntigravityToolsError.unauthorized }
        let restored = try AntigravityToolsClient(port: port, key: key)
        client = restored
        return restored
    }

    func invalidateQuotaRead() {
        readGeneration &+= 1
        refreshing = false
        lastLiveAccountID = nil
        lastLiveRead = nil
    }

    func refresh(force: Bool = false, accountID: String? = nil, includeLiveQuota: Bool = true) async {
        guard enabled, !refreshing else { return }
        if !force, let retryAfter, Date() < retryAfter { return }
        let attempt = revision
        let reading = readGeneration
        refreshing = true
        defer { if attempt == revision && reading == readGeneration { refreshing = false } }
        do {
            let local = try configuredClient()
            var catalog = try await list(local)
            guard revision == attempt, readGeneration == reading, !Task.isCancelled else { return }
            let selected = accountID ?? catalog.managerAccountID
            if includeLiveQuota, let selected, let index = catalog.accounts.firstIndex(where: { $0.id == selected && $0.canSelect }),
               force || selected != lastLiveAccountID || lastLiveRead.map({ Date().timeIntervalSince($0) >= 300 }) ?? true {
                do {
                    let data = try await local.data(["accounts", selected, "quota"])
                    let quota = try JSONDecoder().decode(AntigravityQuota.self, from: data)
                    guard revision == attempt, readGeneration == reading, !Task.isCancelled else { return }
                    catalog.accounts[index].quota = quota
                    lastLiveAccountID = selected
                    lastLiveRead = Date()
                } catch {
                    guard revision == attempt, readGeneration == reading, !Task.isCancelled else { return }
                    accept(catalog)
                    recordFailure(error)
                    return
                }
            }
            accept(catalog)
        } catch {
            if revision == attempt, readGeneration == reading, !Task.isCancelled { recordFailure(error) }
        }
    }

    private func accept(_ catalog: AntigravityAccountDirectory) {
        if directory?.managerAccountID != catalog.managerAccountID { selectionRevision &+= 1 }
        connectionError = nil
        retryAfter = nil
        if directory != catalog { directory = catalog }
        let now = Date()
        fetchedAt = now
        if let cacheURL, let data = try? JSONEncoder().encode(Cache(date: now, port: port, directory: catalog)) {
            try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: cacheURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cacheURL.path)
        }
    }

    private func recordFailure(_ error: Error) {
        connectionError = error.localizedDescription
        retryAfter = Date().addingTimeInterval(60)
    }
}

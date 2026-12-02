import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct AntigravityStoreTests {
    @Test func connectionPersistsOnlyAfterAuthorizationAndDisconnectDropsSnapshot() async throws {
        let suite = "tests.tools.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("usage.json")
        var saved: String?
        var fail = true
        let directory = try AntigravityAccountDirectory.decode(Data(#"{"accounts":[],"current_account_id":null}"#.utf8))
        let store = AntigravityStore(defaults: defaults, cacheURL: file, readKey: { _ in saved }, saveKey: { saved = $0; _ = $1 }, list: { _ in
            if fail { throw AntigravityToolsError.unauthorized }
            return directory
        })
        await #expect(throws: AntigravityToolsError.unauthorized) { try await store.connect(port: 8045, key: "test-only") }
        #expect(!store.enabled && saved == nil)
        fail = false
        try await store.connect(port: 8045, key: "test-only")
        #expect(store.enabled && saved == "test-only")
        #expect(store.directory == directory)
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("test-only"))
        let reopened = AntigravityStore(defaults: defaults, cacheURL: file)
        #expect(reopened.directory == directory)
        fail = true
        await store.refresh()
        #expect(store.connectionError != nil && store.directory == directory)
        try store.disconnect()
        #expect(!store.enabled && saved == nil && store.directory == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func lateConnectionCannotReenableAfterDisconnect() async throws {
        let defaults = try #require(UserDefaults(suiteName: "tests.tools.\(UUID().uuidString)"))
        var pending: CheckedContinuation<AntigravityAccountDirectory, Never>?
        let store = AntigravityStore(defaults: defaults, cacheURL: nil, readKey: { _ in nil }, saveKey: { _,_ in }, list: { _ in
            await withCheckedContinuation { pending = $0 }
        })
        let task = Task { try await store.connect(port: 8045, key: "test") }
        while pending == nil { await Task.yield() }
        try store.disconnect()
        pending?.resume(returning: .init(accounts: [], managerAccountID: nil))
        _ = try? await task.value
        #expect(!store.enabled && store.directory == nil)
    }
}

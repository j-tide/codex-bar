import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct AntigravitySwitchTransportTests {
    func store() async throws -> AntigravityStore {
        let suite = try #require(UserDefaults(suiteName: "tests.desktop-switch.\(UUID().uuidString)"))
        let store = AntigravityStore(defaults: suite, cacheURL: nil, readKey: { _ in nil }, saveKey: { _,_ in },
            list: { _ in try AntigravityAccountDirectory.decode(AntigravitySwitchTests.catalog) })
        try await store.connect(port: 8045, key: "fixture")
        return store
    }

    @Test func unverifiedListenerNeverReceivesDesktopAction() async throws {
        let store = try await store()
        var calls = 0
        let switcher = AntigravityDesktopSwitch(desktopOwnsPort: { _ in false }, perform: { _,_ in calls += 1 })
        await switcher.select("B", in: store)
        #expect(calls == 0)
        if case .rejected = switcher.state {} else { Issue.record("Expected an unavailable desktop target") }
    }

    @Test func acceptedSwitchStillRequiresAnIndependentDesktopCheck() async throws {
        let store = try await store()
        let switcher = AntigravityDesktopSwitch(desktopOwnsPort: { _ in true }, perform: { _,_ in })
        #expect(switcher.confirmedAccount(in: store) == nil)
        switcher.confirmFromDesktop("A", in: store)
        #expect(switcher.confirmedAccount(in: store)?.id == "A")
        await switcher.select("B", in: store)
        #expect(switcher.state == .waiting("B"))
        #expect(switcher.confirmedAccount(in: store) == nil)
        switcher.confirmFromDesktop("B", in: store)
        #expect(switcher.confirmedAccount(in: store)?.id == "B")
        try store.disconnect()
        #expect(switcher.confirmedAccount(in: store) == nil)
    }

    @Test func earlierCatalogCannotOverwriteThePostSwitchRead() async throws {
        let defaults = try #require(UserDefaults(suiteName: "tests.catalog-race.\(UUID().uuidString)"))
        let before = try AntigravityAccountDirectory.decode(AntigravitySwitchTests.catalog)
        let after = AntigravityAccountDirectory(accounts: before.accounts, managerAccountID: "B")
        var reads = 0
        var stale: CheckedContinuation<AntigravityAccountDirectory, Never>?
        let store = AntigravityStore(defaults: defaults, cacheURL: nil, readKey: { _ in nil }, saveKey: { _,_ in }, list: { _ in
            reads += 1
            if reads == 1 { return before }
            if reads == 2 { return await withCheckedContinuation { stale = $0 } }
            return after
        })
        try await store.connect(port: 8045, key: "test")
        let oldRead = Task { await store.refresh(includeLiveQuota: false) }
        while stale == nil { await Task.yield() }
        let switcher = AntigravityDesktopSwitch(desktopOwnsPort: { _ in true }, perform: { _,_ in })
        await switcher.select("B", in: store)
        stale?.resume(returning: before)
        await oldRead.value
        #expect(store.directory?.managerAccountID == "B")
        #expect(!store.refreshing)
    }

    @Test func repeatedRequestDispatchesOnceAndUncertainOutcomeWaitsForDesktop() async throws {
        let store = try await store()
        var pending: CheckedContinuation<Void, Never>?
        var ids: [String] = []
        let switcher = AntigravityDesktopSwitch(desktopOwnsPort: { _ in true }, perform: { _,id in
            ids.append(id)
            await withCheckedContinuation { pending = $0 }
            throw URLError(.timedOut)
        })
        let first = Task { await switcher.select("B", in: store) }
        while pending == nil { await Task.yield() }
        await switcher.select("B", in: store)
        pending?.resume()
        await first.value
        await switcher.select("B", in: store)
        #expect(ids == ["B"])
        #expect(switcher.state == .waiting("B"))
    }
}

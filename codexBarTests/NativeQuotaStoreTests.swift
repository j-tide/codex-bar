import AppKit
import Foundation
import SwiftUI
import Testing
@testable import codexAppBar

private actor NativeQuotaFixture: AntigravityQuotaSource {
    var response: AntigravityQuotaObservation
    var failure = false
    private var cliUnavailable = false
    private(set) var desktopReads: [Bool] = []
    var delayed = false
    var started = false
    var continuation: CheckedContinuation<AntigravityQuotaObservation, Error>?
    init(email: String) throws {
        response = try AntigravityNativeQuota.statusLine(Data(#"{"email":"\#(email)","quota":{"gemini-weekly":{"remaining_fraction":0.8}}}"#.utf8),sampled:.now)
    }
    func read(expected: AntigravityLoginIdentity?, openDesktop: Bool) async throws -> AntigravityQuotaObservation {
        started = true
        desktopReads.append(openDesktop)
        if cliUnavailable && !openDesktop { throw AntigravityQuotaReadError.missingCLI }
        if failure { throw AntigravityQuotaReadError.timedOut }
        if delayed { return try await withCheckedThrowingContinuation { continuation = $0 } }
        return response
    }
    func delay() { delayed = true }
    func fail() { failure = true }
    func removeCLI() { cliUnavailable = true }
    func switchTo(_ email: String) throws {
        response = try AntigravityNativeQuota.statusLine(Data(#"{"email":"\#(email)","quota":{"gemini-weekly":{"remaining_fraction":0.64}}}"#.utf8), sampled: .now)
    }
    func finish() { continuation?.resume(returning: response); continuation=nil }
}

@MainActor
struct NativeQuotaStoreTests {
    @Test func openingThePopupRefreshesQuotaEvenIfItClosesBeforeTheReadFinishes() async throws {
        let id = try #require(AntigravityLoginIdentity("desktop@example.test"))
        let source = try NativeQuotaFixture(email: id.email)
        await source.delay()
        let library = AntigravityAccountLibrary(file: nil)
        let store = AntigravityStore(library: library, desktop: TestAntigravityDesktop(.signedIn(id)),
                                     quotaSource: source, oauthConfig: { nil })

        let anchorWindow = NSWindow(contentRect: NSRect(x: 200, y: 500, width: 200, height: 24),
                                    styleMask: .borderless, backing: .buffered, defer: false)
        anchorWindow.isReleasedWhenClosed = false
        let anchor = NSView(frame: NSRect(x: 20, y: 0, width: 160, height: 24))
        anchorWindow.contentView?.addSubview(anchor)
        let panel = MenuBarGlassPanel()
        panel.keepsContentAliveOnClose = true
        panel.contentViewController = NSHostingController(rootView: MenuBarPopoverRoot(
            placement: panel.placement,
            content: AntigravityPanel(store: store)
                .environmentObject(LanguageSettings.shared)
                .environmentObject(QuotaDisplaySettings.shared)
                .frame(height: 220)
        ))
        defer { panel.close(); anchorWindow.close() }

        panel.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        let clock = ContinuousClock()
        let startDeadline = clock.now + .seconds(3)
        while await source.continuation == nil, clock.now < startDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(await source.continuation != nil)
        panel.close()
        let closeDeadline = clock.now + .seconds(3)
        while panel.isVisible, clock.now < closeDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        await source.finish()
        #expect(!panel.isVisible)
        let finishDeadline = clock.now + .seconds(3)
        while store.refreshing, clock.now < finishDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(!store.refreshing)
        #expect(library.entries.first?.quota?.minimumRemaining == 80)
        #expect(store.currentAccount?.quota?.minimumRemaining == 80)
        #expect(await source.desktopReads == [false])
    }

    @Test func manualRefreshRecoversAConfirmedDesktopAfterSwitchTimeout() async throws {
        let id = try #require(AntigravityLoginIdentity("desktop@example.test"))
        let desktop = TestAntigravityDesktop(.unavailable)
        let source = try NativeQuotaFixture(email: id.email)
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(id, at: .now)
        let store = AntigravityStore(library: library, desktop: desktop, quotaSource: source,
                                     switchWithTools: { _ in }, switchConfirmationTimeout: .zero)

        await store.switchAccount(to: id)
        #expect(store.currentAccount == nil && store.problem != nil)
        await desktop.setWhenOpened(.signedIn(id))
        await store.refresh(force: true, desktopMode: .onCLIFailure)

        #expect(store.currentAccount?.identity == id)
        #expect(store.currentAccount?.quota != nil)
        #expect(store.problem == nil)
        #expect(await source.desktopReads == [true])
    }

    @Test func manualRefreshCanDiscoverTheAccountThroughAClosedDesktopWhenCLIIsMissing() async throws {
        let id = try #require(AntigravityLoginIdentity("desktop@example.test"))
        let desktop = TestAntigravityDesktop(.unavailable, whenOpened: .signedIn(id))
        let source = try NativeQuotaFixture(email: id.email)
        await source.removeCLI()
        let store = AntigravityStore(library: .init(file: nil), desktop: desktop, quotaSource: source)

        await store.refresh(force: true, desktopMode: .onCLIFailure, discoverIfEmpty: true)

        #expect(store.currentAccount?.identity == id && store.accounts.count == 1)
        #expect(store.currentAccount?.quota?.groups?.first?.buckets.first?.remaining == 80)
        #expect(await desktop.observations == [false, true])
        #expect(await source.desktopReads == [false, true])
    }

    @Test func successfulManualRefreshAndFailedBackgroundRefreshKeepTheDesktopClosed() async throws {
        let id = try #require(AntigravityLoginIdentity("desktop@example.test"))
        let desktop = TestAntigravityDesktop(.unavailable, whenOpened: .signedIn(id))
        let source = try NativeQuotaFixture(email: id.email)
        let store = AntigravityStore(library: .init(file: nil), desktop: desktop, quotaSource: source)

        await store.refresh(force: true, desktopMode: .onCLIFailure)
        #expect(store.currentAccount == nil)
        #expect(store.accounts.first { $0.identity == id }?.quota?.groups?.first?.buckets.first?.remaining == 80)
        await source.removeCLI()
        await store.refresh(force: true)
        #expect(store.currentAccount == nil && store.accounts.count == 1)
        #expect(await desktop.observations == [false, false])
        #expect(await source.desktopReads == [false, false])
    }

    @Test func anUnconfirmedDesktopDoesNotRetryTheCLIOrGuessAnAccount() async throws {
        let desktop = TestAntigravityDesktop(.unavailable)
        let source = try NativeQuotaFixture(email: "unused@example.test")
        await source.removeCLI()
        let store = AntigravityStore(library: .init(file: nil), desktop: desktop, quotaSource: source)

        await store.refresh(force: true, desktopMode: .onCLIFailure)
        #expect(store.currentAccount == nil && store.accounts.isEmpty)
        #expect(store.quotaProblem == AntigravityQuotaReadError.missingCLI.localizedDescription)
        #expect(await desktop.observations == [false, true])
        #expect(await source.desktopReads == [false])
    }

    @Test func theDesktopConfirmedAccountStaysPinnedWhenWindowAccessIsLost() async throws {
        let first = try #require(AntigravityLoginIdentity("first@example.test"))
        let second = try #require(AntigravityLoginIdentity("second@example.test"))
        let desktop = TestAntigravityDesktop(.signedIn(second))
        let native = try NativeQuotaFixture(email: second.email)
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(first, at: .now)
        try library.remember(second, at: .now)
        let store = AntigravityStore(library: library, desktop: desktop, quotaSource: native)
        #expect(store.accounts.count == 2 && store.currentAccount == nil)
        await store.refresh(force: true)
        #expect(store.orderedAccounts.map(\.identity) == [second, first] && store.currentAccount?.identity == second)
        #expect(store.currentAccount?.quota?.groups?.first?.buckets.first?.remaining == 80)

        await desktop.setObservationError(.accessibility)
        try await native.switchTo(first.email)
        await store.refresh(force: true)
        #expect(store.orderedAccounts.first?.identity == second && store.currentAccount?.identity == second)
        #expect(store.accounts.first { $0.identity == first }?.quota == nil)

        await desktop.setObservationError(nil)
        await desktop.show(.signedIn(first))
        await store.refresh(force: true)
        #expect(store.orderedAccounts.first?.identity == first && store.currentAccount?.identity == first)
        #expect(store.currentAccount?.quota?.groups?.first?.buckets.first?.remaining == 64)
        await native.fail()
        await store.refresh(force: true)
        #expect(store.currentAccount?.identity == first && store.accounts.allSatisfy { $0.quota != nil })
    }

    @Test func desktopSignOutAndAccountConflictCannotPromoteAnotherAccount() async throws {
        let desktopID = try #require(AntigravityLoginIdentity("desktop@example.test"))
        let native = try NativeQuotaFixture(email: "different@example.test")
        let desktop = TestAntigravityDesktop(.signedOut)
        let store = AntigravityStore(library: .init(file: nil), desktop: desktop, quotaSource: native)
        await store.refresh(force: true, discoverIfEmpty: true)
        #expect(store.currentAccount == nil && store.accounts.isEmpty)
        #expect(await !native.started)
        await desktop.show(.signedIn(desktopID))
        await store.refresh(force: true, discoverIfEmpty: true)
        #expect(store.currentAccount?.identity == desktopID && store.currentAccount?.quota == nil)
        #expect(store.accounts.count == 1 && store.quotaProblem != nil)
    }

    @Test func aFreshInstallCanDiscoverACLIAccountBeforeAnyAccountsAreImported() async throws {
        let native = try NativeQuotaFixture(email: "native@example.test")
        let store = AntigravityStore(library: .init(file: nil), desktop: TestAntigravityDesktop(.unavailable), quotaSource: native)
        await store.refresh(force: true, discoverIfEmpty: true)
        #expect(store.accounts.map(\.email) == ["native@example.test"])
        #expect(store.accounts.first?.quota?.hasReadings == true)
        #expect(store.currentAccount == nil)
    }

    @Test func aRowRefreshCannotAssignAnotherDesktopAccountsQuota() async throws {
        let active = try #require(AntigravityLoginIdentity("active@example.test"))
        let other = try #require(AntigravityLoginIdentity("other@example.test"))
        let source = try NativeQuotaFixture(email: active.email)
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(active, at: .now)
        try library.remember(other, at: .now)
        let store = AntigravityStore(library: library, desktop: TestAntigravityDesktop(.signedIn(active)), quotaSource: source)
        await store.refresh(force: true, desktopMode: .open, expectedAccount: other)
        #expect(await !source.started)
        #expect(store.quotaProblem != nil && store.accounts.allSatisfy { $0.quota == nil })
        await store.refresh(force: true, desktopMode: .open, expectedAccount: active)
        #expect(store.currentAccount?.quota != nil && store.quotaProblem == nil)
        #expect(store.accounts.first { $0.identity == other }?.quota == nil)
    }

    @Test func oldQuotaCannotMoveBetweenAccountsAndSurvivesServiceFailure() async throws {
        let a = try #require(AntigravityLoginIdentity("a@example.test"))
        let b = try #require(AntigravityLoginIdentity("b@example.test"))
        let desktop = TestAntigravityDesktop(.signedIn(a))
        let quota = try NativeQuotaFixture(email: a.email)
        let library = AntigravityAccountLibrary(file:nil)
        try library.remember(a,at:.now)
        try library.remember(b,at:.now)
        let store = AntigravityStore(library:library,desktop:desktop,quotaSource:quota)
        await store.refresh(force:true)
        let initial = try #require(store.currentAccount?.quota)
        #expect(initial.groups?.first?.buckets.first?.remaining == 80)
        await quota.fail()
        await store.refresh(force:true)
        #expect(store.quotaProblem != nil && store.currentAccount?.quota == initial)
        await desktop.show(.signedIn(b))
        await store.checkDesktop(interactive:true)
        #expect(store.currentAccount?.identity == b && store.currentAccount?.quota == nil)
        #expect(store.accounts.first(where:{$0.identity == a})?.quota == initial)
    }

    @Test func lateResultAfterSwitchDoesNotOverwriteAnotherAccount() async throws {
        let a = try #require(AntigravityLoginIdentity("a@example.test"))
        let b = try #require(AntigravityLoginIdentity("b@example.test"))
        let desktop = TestAntigravityDesktop(.signedIn(a))
        let quota = try NativeQuotaFixture(email:a.email)
        let library = AntigravityAccountLibrary(file:nil)
        try library.remember(a,at:.now); try library.remember(b,at:.now)
        let store=AntigravityStore(library:library,desktop:desktop,quotaSource:quota)
        await quota.delay()
        let pending=Task { await store.refresh(force:true) }
        while !(await quota.started) { await Task.yield() }
        await store.begin(.activate(b))
        await desktop.show(.signedIn(b)); await store.checkDesktop(interactive:false)
        await quota.finish(); await pending.value
        #expect(store.currentAccount?.identity == b && store.currentAccount?.quota == nil)
        #expect(store.accounts.allSatisfy { $0.quota == nil })
    }

    @Test func captureStoresOnlyDocumentedQuotaProjection() throws {
        let data=Data(#"{"email":"a@example.test","quota":{"gemini-5h":{"remaining_fraction":0.52,"extra":"private"}},"session_id":"synthetic","conversation_title":"private","ignored":"private"}"#.utf8)
        let projection=try AntigravityNativeQuota.projectStatusLine(data)
        let json=try #require(JSONSerialization.jsonObject(with: projection) as? [String:Any])
        #expect(Set(json.keys) == Set(["email","quota"]))
        #expect(!String(decoding:projection,as:UTF8.self).contains("private"))
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let name="codexbar-usage-"+UUID().uuidString
        let directory=root.appendingPathComponent(name)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        defer { try? FileManager.default.removeItem(at:root) }
        let input=Pipe(); try input.fileHandleForWriting.write(contentsOf:data);try input.fileHandleForWriting.close()
        try AntigravityQuotaCapture.receive(directoryName:name,input:input.fileHandleForReading,temporaryRoot:root)
        let observed=try Data(contentsOf:directory.appendingPathComponent(AntigravityQuotaCapture.filename))
        #expect(try AntigravityNativeQuota.statusLine(observed,sampled:.now).email == "a@example.test")
        #expect(throws:(any Error).self) { try AntigravityQuotaCapture.receive(directoryName:"../untrusted",input:.nullDevice,temporaryRoot:root) }
    }

    @Test func passiveRefreshWithinVisibleIntervalUsesCachedQuotaWithoutRequerying() async throws {
        let id = try #require(AntigravityLoginIdentity("cached@example.test"))
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var current = start
        let reading = try AntigravityNativeQuota.statusLine(
            Data(#"{"email":"cached@example.test","quota":{"gemini-5h":{"remaining_fraction":0.72}}}"#.utf8),
            sampled: start
        )
        let desktop = TestAntigravityDesktop(.signedIn(id))
        let source = try NativeQuotaFixture(email: id.email)
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(id, at: start)
        try library.setQuota(reading.quota, for: id)
        let store = AntigravityStore(library: library, desktop: desktop, quotaSource: source, now: { current })

        await store.refresh(force: false, discoverIfEmpty: false, minimumInterval: 120)
        #expect(await desktop.observations.isEmpty)
        #expect(await !source.started)

        current = start.addingTimeInterval(121)
        await store.refresh(force: false, discoverIfEmpty: false, minimumInterval: 120)
        #expect(await desktop.observations == [false])
        #expect(await source.started)
    }

    @Test func quotaReaderRequiresIdentityFromTheCLIItself() async throws {
        let table = """
        Gemini Models\tWeekly Limit Remaining\t34%\t2026-12-08T06:05:17Z
        Gemini Models\tFive Hour Limit Remaining\t55%\t2026-12-05T12:26:01Z
        Claude and GPT models\tWeekly Limit Remaining\t100%\t1970-01-01T00:00:00Z
        Claude and GPT models\tFive Hour Limit Remaining\t100%\t1970-01-01T00:00:00Z
        """
        let reader = AntigravityQuotaReader(execute: { Data(table.utf8) })
        let verified = try #require(AntigravityLoginIdentity("verified@example.test"))

        await #expect(throws: AntigravityQuotaReadError.unavailable) {
            _ = try await reader.read(expected: nil, openDesktop: false)
        }
        await #expect(throws: AntigravityQuotaReadError.unavailable) {
            _ = try await reader.read(expected: verified, openDesktop: false)
        }
        let labeled = AntigravityQuotaReader(execute: { Data("Account: verified@example.test\n\(table)".utf8) })
        let observation = try await labeled.read(expected: verified, openDesktop: false)
        let different = try #require(AntigravityLoginIdentity("different@example.test"))
        await #expect(throws: AntigravityQuotaReadError.mismatchedAccount) {
            _ = try await labeled.read(expected: different, openDesktop: false)
        }
        #expect(observation.email == verified.email)
        let groups = try #require(observation.quota.groups)
        let geminiRemaining = groups[0].buckets.compactMap(\.remaining)
        #expect(geminiRemaining.count == 2)
        #expect(abs(geminiRemaining[0] - 34) < 0.0001)
        #expect(abs(geminiRemaining[1] - 55) < 0.0001)
    }
}

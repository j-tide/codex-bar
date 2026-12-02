import Foundation
import Testing
@testable import codexAppBar

actor TestAntigravityDesktop: AntigravityAccountSurface {
    var evidence: AntigravitySessionEvidence
    var requests: [AntigravityLoginIdentity?] = []
    var block = false
    var deferred: CheckedContinuation<AntigravityLoginStep, Never>?
    init(_ evidence: AntigravitySessionEvidence) { self.evidence = evidence }
    private var denied = false
    func denyAccessibility(_ value: Bool) { denied = value }
    func observe(interactive: Bool) async throws -> AntigravitySessionEvidence {
        if denied { throw NativeAntigravityError.accessibility }
        return evidence
    }
    func show(_ value: AntigravitySessionEvidence) { evidence = value }
    var submittedCodes = 0
    func focusAuthorizationCode() async throws -> Bool { evidence == .authorizationCode }
    func submitAuthorizationCode(_ code: String) async throws {
        guard evidence == .authorizationCode, code == "isolation-fixture" else { throw NativeAntigravityError.needsLogin }
        submittedCodes += 1
    }
    func deferNext() { block = true }
    func resume() { deferred?.resume(returning: .browser); deferred = nil }
    func beginLogin(target: AntigravityLoginIdentity?, replacing: AntigravityLoginIdentity?) async throws -> AntigravityLoginStep {
        requests.append(target)
        if block { block = false; return await withCheckedContinuation { deferred = $0 } }
        return .browser
    }
}

@MainActor
struct AntigravityStoreTests {
    @Test func permissionRecoveryStaysAttachedToTheInitiatedAction() async throws {
        let identity = try #require(AntigravityLoginIdentity("test@example.test"))
        let desktop = TestAntigravityDesktop(.signedIn(identity))
        let store = AntigravityStore(library: .init(file: nil), desktop: desktop)
        await desktop.denyAccessibility(true)
        await store.checkDesktop(interactive: false)
        #expect(store.login == .idle)
        await store.begin(.add)
        #expect(store.login == .failed(.add, needsAccessibility: true))
        await desktop.denyAccessibility(false)
        await store.checkDesktop(interactive: false)
        #expect(store.login == .failed(.add, needsAccessibility: true))
        #expect(store.accounts.isEmpty)
        await store.retryLogin()
        #expect(store.login == .idle && store.currentAccount?.identity == identity)
        await desktop.denyAccessibility(true)
        await store.begin(.add)
        store.cancel()
        #expect(store.login == .idle && store.currentAccount?.identity == identity)
    }

    @Test func registeringCurrentAccountAndWaitingForTheRequestedIdentity() async throws {
        let alpha = try #require(AntigravityLoginIdentity("alpha@example.test"))
        let beta = try #require(AntigravityLoginIdentity("beta@example.test"))
        let other = try #require(AntigravityLoginIdentity("other@example.test"))
        let desktop = TestAntigravityDesktop(.signedIn(alpha))
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(beta, at: .now)
        let store = AntigravityStore(library: library, desktop: desktop, pollInterval: .seconds(120))
        await store.begin(.add)
        #expect(store.currentAccount?.identity == alpha)
        #expect(await desktop.requests.isEmpty)
        await store.begin(.activate(beta))
        #expect(store.currentAccount == nil)
        #expect(store.login == .waiting(.activate(beta), .browser))
        await store.begin(.activate(beta))
        #expect(await desktop.requests == [beta])
        await desktop.show(.signedIn(other))
        await store.checkDesktop(interactive: true)
        #expect(store.currentAccount == nil && store.problem != nil)
        await desktop.show(.signedIn(beta))
        await store.checkDesktop(interactive: false)
        #expect(store.currentAccount?.identity == beta && store.login == .idle)
        await desktop.show(.signedOut)
        await store.checkDesktop(interactive: false)
        #expect(store.currentAccount == nil)
    }

    @Test func canceledOperationCannotPublishALateResult() async throws {
        let id = try #require(AntigravityLoginIdentity("work@example.test"))
        let desktop = TestAntigravityDesktop(.signedOut)
        let store = AntigravityStore(library: .init(file: nil), desktop: desktop)
        await desktop.deferNext()
        let attempt = Task { await store.begin(.add) }
        while await desktop.deferred == nil { await Task.yield() }
        store.cancel()
        await desktop.show(.signedIn(id))
        await desktop.resume()
        await attempt.value
        #expect(store.login == .idle && store.currentAccount == nil && store.accounts.isEmpty)
    }
}

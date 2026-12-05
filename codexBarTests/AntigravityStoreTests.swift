import Foundation
import Testing
@testable import codexAppBar

actor TestAntigravityDesktop: AntigravityAccountSurface {
    var evidence: AntigravitySessionEvidence
    private var evidenceWhenOpened: AntigravitySessionEvidence?
    private let settingsEvidence: AntigravitySessionEvidence?
    private(set) var observations: [Bool] = []
    private(set) var settingsProbes = 0
    private var observationError: NativeAntigravityError?
    var requests: [AntigravityLoginIdentity?] = []
    var block = false
    var deferred: CheckedContinuation<AntigravityLoginStep, Never>?
    init(_ evidence: AntigravitySessionEvidence, whenOpened: AntigravitySessionEvidence? = nil,
         settingsEvidence: AntigravitySessionEvidence? = nil) {
        self.evidence = evidence
        self.evidenceWhenOpened = whenOpened
        self.settingsEvidence = settingsEvidence
    }
    func observe(_ mode: AntigravityDesktopObservationMode) async throws -> AntigravitySessionEvidence {
        observations.append(mode == .interactive)
        if let observationError { throw observationError }
        switch mode {
        case .visibleOnly: return evidence
        case .runningSettings:
            settingsProbes += 1
            return settingsEvidence ?? evidence
        case .interactive: return evidenceWhenOpened ?? evidence
        }
    }
    func show(_ value: AntigravitySessionEvidence) { evidence = value }
    func setWhenOpened(_ value: AntigravitySessionEvidence?) { evidenceWhenOpened = value }
    func setObservationError(_ error: NativeAntigravityError?) { observationError = error }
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
    @Test func backgroundSettingsConfirmTheCurrentAccountWithoutUsingForeignCLIQuota() async throws {
        let id = try #require(AntigravityLoginIdentity("desktop@example.test"))
        let desktop = TestAntigravityDesktop(.unavailable, settingsEvidence: .signedIn(id))
        let library = AntigravityAccountLibrary(file: nil)
        let quota = try AntigravityNativeQuota.statusLine(
            Data(#"{"email":"desktop@example.test","quota":{"gemini-weekly":{"remaining_fraction":0.6}}}"#.utf8), sampled: .now
        ).quota
        try library.remember(id, at: .now)
        try library.setQuota(quota, for: id)
        let reader = AntigravityQuotaReader(execute: {
            Data(#"{"email":"cli@example.test","quota":{"gemini-weekly":{"remaining_fraction":0.7}}}"#.utf8)
        })
        let store = AntigravityStore(library: library, desktop: desktop, quotaSource: reader, oauthConfig: { nil })

        await store.refresh(force: true, confirmDesktopIfNeeded: true)
        #expect(store.currentAccount?.identity == id)
        #expect(store.currentAccount?.quota == quota)
        #expect(store.accounts.map(\.identity) == [id])
        #expect(await desktop.settingsProbes == 1)
        #expect(await desktop.observations == [false])

        await store.refresh(force: true, confirmDesktopIfNeeded: true)
        #expect(store.currentAccount?.identity == id)
        #expect(await desktop.settingsProbes == 1)
    }

    @Test func cliQuotaDoesNotEstablishOrReplaceTheCurrentDesktopAccount() async throws {
        let cli = try #require(AntigravityLoginIdentity("cli@example.test"))
        let desktopIdentity = try #require(AntigravityLoginIdentity("desktop@example.test"))
        let desktop = TestAntigravityDesktop(.unavailable)
        let source = AntigravityQuotaReader(execute: {
            Data(#"{"email":"cli@example.test","quota":{"gemini-5h":{"remaining_fraction":0.7}}}"#.utf8)
        })
        let store = AntigravityStore(library: .init(file: nil), desktop: desktop, quotaSource: source, oauthConfig: { nil })

        await store.refresh(force: true, discoverIfEmpty: true)
        #expect(store.currentAccount == nil)
        #expect(store.verifiedAt == nil)
        #expect(store.accounts.first { $0.identity == cli }?.quota?.hasReadings == true)

        await desktop.show(.signedIn(desktopIdentity))
        await store.checkDesktop(interactive: false)
        await desktop.show(.unavailable)
        await store.refresh(force: true)
        #expect(store.currentAccount?.identity == desktopIdentity)
        #expect(store.currentAccount?.quota == nil)
        #expect(store.quotaProblem == AntigravityQuotaReadError.mismatchedAccount.localizedDescription)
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

    @Test func authorizationCodeCanBeSubmittedDuringBrowserWaitAndReturnsSubmissionOutcome() async throws {
        let id = try #require(AntigravityLoginIdentity("browser@example.test"))
        let desktop = TestAntigravityDesktop(.signedOut)
        let store = AntigravityStore(library: .init(file: nil), desktop: desktop, pollInterval: .seconds(120))

        await store.begin(.add)
        #expect(store.login == .waiting(.add, .browser))

        // Invalid submission while desktop hasn't shown code field fails cleanly and keeps waiting.
        let rejected = await store.submitAuthorizationCode("bad-code")
        #expect(!rejected)
        #expect(store.login == .waiting(.add, .browser))
        #expect(store.problem != nil)

        // Once the desktop shows the code input, submitting directly from .browser succeeds without waiting for poll.
        await desktop.show(.authorizationCode)
        let accepted = await store.submitAuthorizationCode("  isolation-fixture  ")
        #expect(accepted)
        #expect(await desktop.submittedCodes == 1)
        #expect(store.problem == nil)

        await desktop.show(.signedIn(id))
        await store.checkDesktop(interactive: false)
        #expect(store.currentAccount?.identity == id && store.login == .idle)
    }

    @Test func autoVerifiesWhenSignInScreenClosesIntoWorkspaceWithoutAuthorizationCode() async throws {
        let target = try #require(AntigravityLoginIdentity("oauth@example.test"))
        let desktop = TestAntigravityDesktop(.signedOut)
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(target, at: .now)
        let store = AntigravityStore(library: library, desktop: desktop, pollInterval: .milliseconds(50))

        await store.begin(.activate(target))
        #expect(store.login == .waiting(.activate(target), .browser))
        try await Task.sleep(for: .milliseconds(160))
        // While still on sign-in screen, passive polling must not steal focus with interactive checks.
        let beforeRedirect = await desktop.observations
        #expect(beforeRedirect.filter { $0 }.count == 1)
        #expect(store.login == .waiting(.activate(target), .browser))

        // Browser OAuth succeeds without auth code and Antigravity returns to main workspace (.unavailable passively).
        await desktop.setWhenOpened(.signedIn(target))
        await desktop.show(.unavailable)
        for _ in 0..<40 {
            if store.login == .idle { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(store.login == .idle)
        #expect(store.currentAccount?.identity == target)
        #expect(await desktop.observations.filter { $0 }.count == 2)
    }

    @Test func manualVerifyPendingLoginConfirmsAccountWhenPassiveWindowIsUnavailable() async throws {
        let target = try #require(AntigravityLoginIdentity("manual@example.test"))
        let desktop = TestAntigravityDesktop(.unavailable)
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(target, at: .now)
        let store = AntigravityStore(library: library, desktop: desktop, pollInterval: .seconds(120))

        await store.begin(.activate(target))
        #expect(store.login == .waiting(.activate(target), .browser))
        #expect(store.currentAccount == nil)

        await desktop.setWhenOpened(.signedIn(target))
        await store.verifyPendingLogin()
        #expect(!store.verifyingLogin)
        #expect(store.login == .idle)
        #expect(store.currentAccount?.identity == target)
    }
}

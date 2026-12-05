import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct AntigravitySwitchTests {
    @Test func switchingWaitsForTheTargetDesktopIdentityWithoutOpeningSignIn() async throws {
        let current = try #require(AntigravityLoginIdentity("current@example.test"))
        let target = try #require(AntigravityLoginIdentity("target@example.test"))
        let desktop = TestAntigravityDesktop(.signedIn(current))
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(target, at: .now)
        var switched: [AntigravityLoginIdentity] = []
        let store = AntigravityStore(library: library, desktop: desktop, switchWithTools: {
            switched.append($0)
            await desktop.show(.signedOut)
        })
        await store.checkDesktop(interactive: false)

        let pending = Task { await store.switchAccount(to: target) }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: .seconds(1))
        while clock.now < deadline, await desktop.observations.count < 2 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.login == .switching(target))
        #expect(store.currentAccount?.identity == current)
        #expect(store.problem == nil)
        await desktop.show(.signedIn(target))
        await pending.value

        #expect(switched == [target])
        #expect(store.currentAccount?.identity == target)
        #expect(store.login == .idle)
        #expect(store.problem == nil)
        #expect(await desktop.requests.isEmpty)
    }

    @Test func anUnconfirmedSwitchCannotBecomeCurrentFromAQuotaResponse() async throws {
        let current = try #require(AntigravityLoginIdentity("current@example.test"))
        let target = try #require(AntigravityLoginIdentity("target@example.test"))
        let desktop = TestAntigravityDesktop(.signedIn(current))
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(target, at: .now)
        let source = AntigravityQuotaReader(execute: {
            Data(#"{"email":"target@example.test","quota":{"gemini-5h":{"remaining_fraction":0.7}}}"#.utf8)
        })
        let store = AntigravityStore(library: library, desktop: desktop, quotaSource: source,
                                     switchWithTools: { _ in await desktop.show(.authorizationCode) },
                                     switchConfirmationTimeout: .zero)
        await store.checkDesktop(interactive: false)

        await store.switchAccount(to: target)
        let timeout = AntigravityToolsSwitchError.desktopConfirmationTimedOut.localizedDescription
        #expect(store.login == .idle && store.currentAccount == nil)
        #expect(store.problem == timeout)
        await desktop.show(.unavailable)
        await store.refresh(force: true)
        #expect(store.currentAccount == nil && store.problem == timeout)
        #expect(store.accounts.first { $0.identity == target }?.quota != nil)
    }

    @Test func cliLoginFailureDoesNotInvalidateTheConfirmedDesktopSwitch() async throws {
        let target = try #require(AntigravityLoginIdentity("target@example.test"))
        let desktop = TestAntigravityDesktop(.unavailable)
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(target, at: .now)
        let source = AntigravityQuotaReader(execute: { throw AntigravityQuotaReadError.needsLogin })
        let store = AntigravityStore(library: library, desktop: desktop, quotaSource: source,
                                     switchWithTools: { _ in await desktop.show(.signedIn(target)) })
        await store.switchAccount(to: target)
        await desktop.show(.unavailable)
        await store.refresh(force: true)

        #expect(store.currentAccount?.identity == target)
        #expect(store.problem == nil)
        #expect(store.quotaProblem == AntigravityQuotaReadError.unavailable.localizedDescription)
    }

    @Test func missingSavedSessionLeavesTheCurrentAccountSignedIn() async throws {
        let current = try #require(AntigravityLoginIdentity("current@example.test"))
        let target = try #require(AntigravityLoginIdentity("target@example.test"))
        let desktop = TestAntigravityDesktop(.signedIn(current))
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(target, at: .now)
        let store = AntigravityStore(library: library, desktop: desktop,
                                     switchWithTools: { _ in throw AntigravityToolsSwitchError.accountUnavailable })
        await store.checkDesktop(interactive: false)

        await store.switchAccount(to: target)

        #expect(store.currentAccount?.identity == current)
        #expect(store.problem == AntigravityToolsSwitchError.accountUnavailable.localizedDescription)
        #expect(await desktop.requests.isEmpty)
    }

    @Test func toolsSwitchMatchesTheExactAccount() throws {
        let target = try #require(AntigravityLoginIdentity("target@example.test"))
        let id = "B9EAE48E-49D3-4E89-BC6D-E1A76104AE1C"
        let index = Data("""
        {"accounts":[{"id":"ADC321C2-8FC7-4D78-9CB9-F34B35DA05BD","email":"other-target@example.test"},
                      {"id":"\(id)","email":"TARGET@example.test"}]}
        """.utf8)
        #expect(try AntigravityToolsSwitch.accountID(for: target, in: index) == id)
        let partial = try #require(AntigravityLoginIdentity("get@example.test"))
        #expect(throws: AntigravityToolsSwitchError.accountUnavailable) {
            try AntigravityToolsSwitch.accountID(for: partial, in: index)
        }
    }

    @Test func grantingAccessibilityResumesTheConfirmedSwitchOnce() async throws {
        let target = try #require(AntigravityLoginIdentity("target@example.test"))
        let desktop = TestAntigravityDesktop(.signedOut)
        await desktop.setObservationError(.accessibility)
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(target, at: .now)
        let store = AntigravityStore(library: library, desktop: desktop, pollInterval: .seconds(120))
        var retry: AntigravityStore.AccessibilityRetry?

        await store.begin(.activate(target), onAccessibilityRequired: { retry = $0 })
        #expect(store.needsAccessibilityPermission)
        #expect(await desktop.requests.isEmpty)

        await desktop.setObservationError(nil)
        let resume = try #require(retry)
        await resume()
        await resume()

        #expect(await desktop.requests == [target])
        #expect(store.login == .waiting(.activate(target), .browser))
        #expect(!store.needsAccessibilityPermission)
        store.cancel()
    }

    @Test func passiveReadClearsPermissionNoticeAfterAccessIsGranted() async throws {
        let identity = try #require(AntigravityLoginIdentity("original@example.test"))
        let desktop = TestAntigravityDesktop(.signedIn(identity))
        let store = AntigravityStore(library: .init(file: nil), desktop: desktop)
        await store.checkDesktop(interactive: false)
        #expect(store.currentAccount?.identity == identity)
        await desktop.setObservationError(.accessibility)
        await store.checkDesktop(interactive: false)
        #expect(store.needsAccessibilityPermission && store.verified == nil)

        await desktop.show(.unavailable)
        await desktop.setObservationError(nil)
        await store.checkDesktop(interactive: false)
        #expect(!store.needsAccessibilityPermission && store.problem == nil)
        #expect(store.verified == nil)
    }

    @Test func unconfiguredOAuthFallsBackToNativeSwitchGuidanceAndPersistsCustomConfig() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("oauth.json")
        try AntigravityOAuthConfigStore.save(
            AntigravityOAuthConfig(clientId: " client-123 ", clientSecret: " secret-456 "),
            to: file
        )
        let loaded = AntigravityOAuthConfigStore.load(file: file, environment: [:])
        #expect(loaded == AntigravityOAuthConfig(clientId: "client-123", clientSecret: "secret-456"))

        let beta = try #require(AntigravityLoginIdentity("beta@example.test"))
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(beta, at: .now)
        let unconfiguredStore = AntigravityStore(
            library: library,
            desktop: TestAntigravityDesktop(.unavailable),
            oauthConfig: { nil }
        )
        #expect(!unconfiguredStore.hasOAuthConfiguration)
        await unconfiguredStore.refreshAccount(beta)
        #expect(unconfiguredStore.quotaProblem?.contains("切换") == true || unconfiguredStore.quotaProblem?.contains("Switch") == true)
        #expect(unconfiguredStore.quotaProblem?.contains("Client ID") != true)

        let configuredStore = AntigravityStore(
            library: library,
            desktop: TestAntigravityDesktop(.unavailable),
            oauthConfig: { loaded }
        )
        #expect(configuredStore.hasOAuthConfiguration)
    }

    @Test func aSwitchUsesOnlyTheConfirmedTarget() throws {
        let id = try #require(AntigravityLoginIdentity("beta@example.test"))
        let account = AntigravityAccount(identity: id, lastSeen: .now, quota: nil)
        var count = 0
        AntigravitySwitchPrompt.request(account, decide: { _ in false }) { count += 1 }
        #expect(count == 0)
        AntigravitySwitchPrompt.request(account, decide: { $0.identity == id }) { count += 1 }
        #expect(count == 1)
    }
}

import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct AntigravitySwitchTests {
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

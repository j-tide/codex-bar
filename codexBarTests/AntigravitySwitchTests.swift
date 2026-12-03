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

    @Test func oauthConfigurationPromptValidatesAndPersistsCredentials() throws {
        var saved: AntigravityOAuthConfig?
        let cancelled = AntigravitySwitchPrompt.promptOAuthConfiguration(
            current: AntigravityOAuthConfig(clientId: "client-1", clientSecret: "secret-1"),
            present: { _ in .alertSecondButtonReturn },
            save: { saved = $0 }
        )
        #expect(!cancelled && saved == nil)

        let confirmed = AntigravitySwitchPrompt.promptOAuthConfiguration(
            current: AntigravityOAuthConfig(clientId: " client-1 ", clientSecret: " secret-1 "),
            present: { _ in .alertFirstButtonReturn },
            save: { saved = $0 }
        )
        #expect(confirmed && saved == AntigravityOAuthConfig(clientId: "client-1", clientSecret: "secret-1"))

        let rejectedEmpty = AntigravitySwitchPrompt.promptOAuthConfiguration(
            current: AntigravityOAuthConfig(clientId: " ", clientSecret: "secret-1"),
            present: { _ in .alertFirstButtonReturn },
            save: { saved = $0 }
        )
        #expect(!rejectedEmpty)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("oauth.json")
        try AntigravityOAuthConfigStore.save(
            AntigravityOAuthConfig(clientId: " client-123 ", clientSecret: " secret-456 "),
            to: file
        )
        let loaded = AntigravityOAuthConfigStore.load(file: file, environment: [:])
        #expect(loaded == AntigravityOAuthConfig(clientId: "client-123", clientSecret: "secret-456"))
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

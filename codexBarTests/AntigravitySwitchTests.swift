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

    @Test func addingAnAccountOffersAccessibilitySettingsWhenNeeded() async throws {
        let identity = try #require(AntigravityLoginIdentity("desktop@example.test"))
        let desktop = TestAntigravityDesktop(.signedIn(identity))
        let store = AntigravityStore(library: .init(file: nil), desktop: desktop)
        var settingsOpenCount = 0

        await desktop.setObservationError(.accessibility)
        await AntigravitySwitchPrompt.add(to: store, openSettings: { settingsOpenCount += 1 })
        #expect(settingsOpenCount == 1)
        #expect(store.login == .idle && store.accounts.isEmpty)
        #expect(store.problem == NativeAntigravityError.accessibility.localizedDescription)

        await desktop.setObservationError(.missingDesktop)
        await AntigravitySwitchPrompt.add(to: store, openSettings: { settingsOpenCount += 1 })
        #expect(settingsOpenCount == 1)
        #expect(store.problem == NativeAntigravityError.missingDesktop.localizedDescription)

        await desktop.setObservationError(nil)
        await AntigravitySwitchPrompt.add(to: store, openSettings: { settingsOpenCount += 1 })
        #expect(settingsOpenCount == 1)
        #expect(store.currentAccount?.identity == identity && store.problem == nil)
        #expect(await desktop.requests.isEmpty)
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

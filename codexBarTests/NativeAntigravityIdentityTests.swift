import Foundation
import Testing
@testable import codexAppBar

struct NativeAntigravityIdentityTests {
    @MainActor @Test func libraryRestoresDistinctPreviouslyObservedAccounts() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("accounts.json")
        let first = try #require(AntigravityLoginIdentity("Work@example.test"))
        let other = try #require(AntigravityLoginIdentity("other@example.test"))
        let library = AntigravityAccountLibrary(file: file)
        try library.remember(first, at: .now)
        try library.remember(first, at: .now)
        try library.remember(other, at: .now)
        #expect(AntigravityAccountLibrary(file: file).entries.map(\.identity) == [first,other])
        try library.forget(other)
        #expect(AntigravityAccountLibrary(file: file).entries.map(\.identity) == [first])
    }
    private func node(_ label: String, action: Bool = false) -> AntigravityScreenItem {
        .init(role: action ? "AXButton" : "AXStaticText", labels: [label], actionable: action, selected: false)
    }

    @Test func identityIsTakenFromDesktopAccountControls() throws {
        let id = try #require(AntigravityLoginIdentity("  Person@Example.Test "))
        let screen = AntigravityScreen(items: [node("General", action: true),node("Account", action: true),
                                              node("Signed in as: Person@Example.Test"),node("Sign out", action: true)])
        #expect(screen.evidence == .signedIn(id))
        #expect(screen.button(AntigravityAccountLabels.logout) == 3)
        #expect(AntigravityScreen(items: [node("Signed in as: Person@Example.Test")]).evidence == .unavailable)
        #expect(AntigravityScreen(items: [node("Sign in with Google",action: true)]).evidence == .signedOut)
        #expect(AntigravityLoginIdentity("session A") == nil)
    }

    @Test func severalSavedAddressesDoNotProveWhichOneIsActive() {
        let view = AntigravityScreen(items: [node("Account"),node("a@example.test"),node("b@example.test"),
                                             node("Add account",action: true),node("Sign out",action: true)])
        #expect(view.evidence == .unavailable)
        #expect(AntigravityAccountLabels.matches("Preferences…",["preferences"]))
    }
}

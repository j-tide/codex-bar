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

    @MainActor @Test func subscriptionValidityIsSavedPerAccountAndSurvivesQuotaRefresh() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("accounts.json")
        let first = try #require(AntigravityLoginIdentity("first@example.test"))
        let second = try #require(AntigravityLoginIdentity("second@example.test"))
        let library = AntigravityAccountLibrary(file: file)
        try library.remember(first, at: .now)
        try library.remember(second, at: .now)
        let store = AntigravityStore(library: library, desktop: TestAntigravityDesktop(.signedIn(first)))
        let expected = DateComponents(year: 2027, month: 1, day: 17)
        let date = try #require(Calendar(identifier: .gregorian).date(from: expected))

        store.setSubscriptionValidThrough(date, for: first)
        #expect(store.accounts.first { $0.identity == first }?.subscriptionValidThrough == expected)
        let observation = try AntigravityNativeQuota.statusLine(
            Data(#"{"email":"first@example.test","quota":{"gemini-weekly":{"remaining_fraction":0.75}}}"#.utf8),
            sampled: .now
        )
        try library.setQuota(observation.quota, for: first)

        let reloaded = AntigravityAccountLibrary(file: file)
        #expect(reloaded.entries.first { $0.identity == first }?.subscriptionValidThrough == expected)
        #expect(reloaded.entries.first { $0.identity == second }?.subscriptionValidThrough == nil)
        try reloaded.setSubscriptionValidThrough(nil, for: first)
        #expect(AntigravityAccountLibrary(file: file).entries.allSatisfy { $0.subscriptionValidThrough == nil })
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

    @Test func opensTheProfileButtonInTheLocalizedDesktopSettings() throws {
        let identity = try #require(AntigravityLoginIdentity("desktop@example.test"))
        let settingURL = try #require(URL(string: "http://127.0.0.1:59128/?settingsOpen=true&settingsScreen=General"))
        let items: [AntigravityScreenItem] = [
            .init(role: "AXWebArea", labels: [], actionable: false, selected: false, url: settingURL),
            .init(role: "AXButton", labels: ["通用"], actionable: true, selected: false, depth: 2),
            .init(role: "AXButton", labels: ["模型配置"], actionable: true, selected: false, depth: 2),
            .init(role: "AXButton", labels: ["Desk User desktop@example.test"], actionable: true, selected: false, depth: 2),
            .init(role: "AXStaticText", labels: [identity.email], actionable: false, selected: false, depth: 3),
        ]
        let settings = AntigravityScreen(items: items)
        #expect(settings.isSettings && settings.accountSettingsButton == 3)
        #expect(settings.button(AntigravityAccountLabels.models) == 2)
        #expect(settings.evidence == .unavailable)
        #expect(settings.observedSession == .signedIn(identity))
        #expect(AntigravityScreen(items: Array(items.dropFirst())).accountSettingsButton == nil)
        #expect(AntigravityScreen(items: Array(items.dropFirst())).observedSession == .unavailable)

        let profile = AntigravityScreen(items: items + [node("账户"), node("电子邮箱 desktop@example.test"), node("退出登录", action: true)])
        #expect(profile.evidence == .signedIn(identity))
        let emailLabel = AntigravityScreen(items: items + [node("Account"), node("Email desktop@example.test"), node("Sign Out", action: true)])
        #expect(emailLabel.evidence == .signedIn(identity))
    }

    @MainActor @Test func importsToolsExportsWithoutReplacingExistingAccountsOrWritingTokens() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("accounts.json")
        let current = try #require(AntigravityLoginIdentity("first@example.test"))
        let quota = try AntigravityNativeQuota.statusLine(Data(#"{"email":"first@example.test","quota":{"gemini-weekly":{"remaining_fraction":0.75}}}"#.utf8), sampled: .now).quota
        let library = AntigravityAccountLibrary(file: file)
        try library.remember(current, at: .now)
        try library.setQuota(quota, for: current)
        let store = AntigravityStore(library: library, desktop: TestAntigravityDesktop(.signedIn(current)))
        await store.checkDesktop(interactive: false)
        let export = Data(#"[{"email":" FIRST@EXAMPLE.TEST ","refresh_token":"fixture-first"},{"email":"two@example.test","refresh_token":"fixture-second"},{"email":"three@example.test","refresh_token":"fixture-third"}]"#.utf8)

        #expect(try store.importAccounts(export) == 2)
        #expect(try store.importAccounts(export) == 0)
        #expect(store.accounts.map(\.email) == ["first@example.test", "two@example.test", "three@example.test"])
        #expect(store.currentAccount?.identity == current && store.currentAccount?.quota == quota)
        #expect(AntigravityAccountLibrary(file: file).entries == store.accounts)
        let written = try String(contentsOf: file, encoding: .utf8)
        #expect(!written.contains("refresh_token") && !written.contains("fixture-"))

        let malformed = Data(#"[{"email":"new@example.test","refresh_token":"fixture-new"},{"email":"also@example.test","access_token":"wrong-format"}]"#.utf8)
        #expect(throws: AntigravityAccountImportError.invalidExport) { try store.importAccounts(malformed) }
        #expect(store.accounts.count == 3)
        #expect(try String(contentsOf: file, encoding: .utf8) == written)
    }

    @Test func severalSavedAddressesDoNotProveWhichOneIsActive() {
        let view = AntigravityScreen(items: [node("Account"),node("a@example.test"),node("b@example.test"),
                                             node("Add account",action: true),node("Sign out",action: true)])
        #expect(view.evidence == .unavailable)
        #expect(AntigravityAccountLabels.matches("Preferences…",["preferences"]))
    }
}

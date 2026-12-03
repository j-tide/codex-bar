import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct NativeAccountAcceptanceTests {
    @Test func twoAccountsSwitchInBothDirectionsIncludingManualAuthorizationCode() async throws {
        let first = try #require(AntigravityLoginIdentity("alpha@example.test"))
        let second = try #require(AntigravityLoginIdentity("beta@example.test"))
        let desktop = TestAntigravityDesktop(.signedIn(first))
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(second, at: .now)
        let store = AntigravityStore(library: library, desktop: desktop, pollInterval: .seconds(60))
        await store.begin(.add)
        #expect(store.currentAccount?.identity == first)
        for (source, target) in [(first,second),(second,first)] {
            await store.begin(.activate(target))
            #expect(store.login == .waiting(.activate(target), .browser))
            #expect(store.currentAccount == nil && store.accounts.count == 2)
            await desktop.show(.authorizationCode)
            await store.checkDesktop(interactive: true)
            #expect(store.login == .waiting(.activate(target), .authorizationCode))
            await store.openAuthorizationCode()
            await store.submitAuthorizationCode("isolation-fixture")
            #expect(store.currentAccount == nil)
            await desktop.show(.signedIn(source))
            await store.checkDesktop(interactive: true)
            #expect(store.currentAccount == nil)
            await desktop.show(.signedIn(target))
            await store.checkDesktop(interactive: false)
            #expect(store.currentAccount?.identity == target && store.login == .idle)
        }
        #expect(await desktop.requests == [second,first])
        #expect(await desktop.submittedCodes == 2)
    }

    @Test func codePromptDetectionUsesFieldLabelsAndNotCodeValues() {
        let page = AntigravityScreen(items: [.init(role: "AXTextField", labels: ["Authorization code"], actionable: false, selected: false)])
        #expect(page.evidence == .authorizationCode)
        #expect(AntigravityScreen(items: [.init(role: "AXTextField", labels: ["Password"], actionable: false, selected: false)]).evidence == .unavailable)
        let chooser = AntigravityScreen(items: [.init(role: "AXButton", labels: ["Studio\nwork@example.test"], actionable: true, selected: false)])
        #expect(chooser.accountButton(["work@example.test"]) == 0)
        #expect(chooser.accountButton(["other@example.test"]) == nil)
    }
}

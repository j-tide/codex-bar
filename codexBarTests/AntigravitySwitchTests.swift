import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct AntigravitySwitchTests {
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

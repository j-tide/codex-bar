import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct AntigravitySwitchTests {
    static let catalog = Data(#"{"accounts":[{"id":"A","email":"alpha@example.test"},{"id":"B","email":"beta@example.test"},{"id":"blocked","email":"locked@example.test","disabled":true}],"current_account_id":"A"}"#.utf8)

    @Test func cancellationAndDisabledAccountsNeverDispatch() throws {
        let directory = try AntigravityAccountDirectory.decode(Self.catalog)
        var sent: [String] = []
        AntigravitySwitchPrompt.request(directory.accounts[1], decide: { _ in false }, perform: { sent.append($0) })
        AntigravitySwitchPrompt.request(directory.accounts[2], decide: { _ in true }, perform: { sent.append($0) })
        #expect(sent.isEmpty)
        AntigravitySwitchPrompt.request(directory.accounts[1], decide: { $0.email == "beta@example.test" }, perform: { sent.append($0) })
        #expect(sent == ["B"])
    }
}

import Foundation
import Testing
@testable import codexAppBar

struct AntigravityAccountsTests {
    @Test func managerSelectionIsScopedByID() throws {
        let data = Data(#"{"accounts":[{"id":"one","email":"same@example.test"},{"id":"two","email":"same@example.test","validation_blocked":true}],"current_account_id":"two"}"#.utf8)
        let directory = try AntigravityAccountDirectory.decode(data)
        #expect(directory.account(directory.managerAccountID)?.id == "two")
        #expect(directory.account("one")?.canSelect == true)
        #expect(directory.account("two")?.canSelect == false)
        #expect(directory.account(nil) == nil)
    }

    @Test func duplicateManagedIDsAreInvalid() {
        let data = Data(#"{"accounts":[{"id":"one","email":"a@example.test"},{"id":"one","email":"b@example.test"}]}"#.utf8)
        #expect(throws: (any Error).self) { try AntigravityAccountDirectory.decode(data) }
    }
}

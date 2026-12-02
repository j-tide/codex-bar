import Foundation
import Testing
@testable import codexAppBar

struct AntigravityToolsClientTests {
    @Test func addressesOnlyTheConfiguredLoopbackPort() throws {
        let client = try AntigravityToolsClient(port: 8045, key: "test-key")
        let request = try client.makeRequest(["accounts", "account/with?characters", "quota"])
        #expect(request.url?.absoluteString == "http://127.0.0.1:8045/api/accounts/account%2Fwith%3Fcharacters/quota")
        #expect(request.value(forHTTPHeaderField: "x-admin-token") == "test-key")
        #expect(request.httpMethod == "GET")
        #expect(throws: AntigravityToolsError.invalidConnection) { try client.makeRequest([".."]) }
    }

    @Test func rejectsMalformedSettings() {
        #expect(throws: AntigravityToolsError.invalidConnection) { try AntigravityToolsClient(port: 0, key: "test") }
        #expect(throws: AntigravityToolsError.invalidConnection) { try AntigravityToolsClient(port: 8045, key: "\n") }
    }
}

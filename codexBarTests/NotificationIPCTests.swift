import Foundation
import XCTest
@testable import codexAppBar

final class NotificationIPCTests: XCTestCase {
    func testBridgePreservesWireKeysAndCanReplyToUnknownActions() throws {
        let command = NotificationIPC.Command(id: "test", action: NotificationIPC.Action.notify.rawValue,
                                              notificationID: "task", title: nil, body: nil, route: "app")
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(command)) as? [String: String]
        XCTAssertEqual(object, ["id": "test", "action": "notify", "notificationID": "task", "route": "app"])
        let unknown = try JSONDecoder().decode(NotificationIPC.Command.self, from: Data(#"{"id":"test","action":"future"}"#.utf8))
        XCTAssertNil(NotificationIPC.Action(rawValue: unknown.action))
        let reply = try JSONDecoder().decode(NotificationIPC.Reply.self, from: Data(#"{"granted":false}"#.utf8))
        XCTAssertEqual(reply.granted, false)
        XCTAssertEqual(NotificationIPC.requestURL(id: "test").lastPathComponent, "test.request.json")
        XCTAssertEqual(NotificationIPC.replyURL(id: "test").lastPathComponent, "test.reply.json")
    }
}

import Foundation

// This file is compiled into both the menu app and the independently identified notifier.
nonisolated enum NotificationIPC {
    enum Action: String { case status, authorize, notify, quit }

    struct Command: Codable {
        let id: String
        let action: String
        let notificationID: String?
        let title: String?
        let body: String?
        let route: String?
    }

    struct Reply: Codable {
        let status: Int?
        let granted: Bool?
        let error: String?
    }

    static let directory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".codex/codexbar/notification-bridge", isDirectory: true)
    static let requestSuffix = ".request.json"

    static func requestURL(id: String) -> URL { directory.appendingPathComponent(id + requestSuffix) }
    static func replyURL(id: String) -> URL { directory.appendingPathComponent(id + ".reply.json") }
}

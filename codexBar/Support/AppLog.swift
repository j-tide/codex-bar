import Foundation
import OSLog

extension Logger {
    nonisolated static let taskNotifications = Logger(subsystem: Bundle.main.bundleIdentifier ?? "codexbar", category: "TaskNotifications")
    nonisolated static let popupLifecycle = Logger(subsystem: "xmasdong.codexAppBar", category: "PopupLifecycle")
}

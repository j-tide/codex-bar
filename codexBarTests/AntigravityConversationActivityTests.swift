import Foundation
import Testing
@testable import codexAppBar

struct AntigravityConversationActivityTests {
    private let first = UUID()
    private let second = UUID()

    @Test func showsOnlyExplicitlyRunningRowsFromTheDesktopSidebar() {
        let screen = AntigravityScreen(items: [
            node("AXWebArea", 0, url: "http://127.0.0.1:59128/"),
            node("AXGroup", 1, "Sidebar"),
            node("AXGroup", 2),
            link(first, "Active task"),
            node("AXButton", 3, "Stop conversation"),
            node("AXGroup", 2),
            link(second, "Running"),
            node("AXButton", 3, "More options"),
            node("AXGroup", 2),
            node("AXLink", 3, "Different origin", url: "http://127.0.0.1:60000/c/\(UUID())"),
            node("AXButton", 3, "Stop conversation"),
            node("AXButton", 1, "Stop generation"),
        ])

        #expect(screen.runningConversations == [.init(id: first, title: "Active task")])
    }

    @Test func bindsTheStopButtonOnlyToItsCurrentConversationComposer() {
        let sidebar = [
            node("AXWebArea", 0, url: "http://127.0.0.1:59128/c/\(second)?project=demo"),
            node("AXGroup", 1, "Sidebar"),
            node("AXGroup", 2),
            link(first, "Idle task"),
            node("AXGroup", 2),
            link(second, "Current task"),
            node("AXGroup", 1),
            node("AXTextArea", 2, "Message input"),
        ]
        let running = AntigravityScreen(items: sidebar + [node("AXButton", 2, "Cancel (⌃C)")])
        let finished = AntigravityScreen(items: sidebar + [node("AXButton", 2, "发送")])

        #expect(running.runningConversations == [.init(id: second, title: "Current task")])
        #expect(finished.runningConversations == [])
    }

    @Test func requiresTheSidebarAndSkipsRowsWithAmbiguousStatus() {
        let web = node("AXWebArea", 0, url: "http://127.0.0.1:59128/")
        #expect(AntigravityScreen(items: [web]).runningConversations == nil)
        let ambiguous = AntigravityScreen(items: [
            web,
            node("AXGroup", 1, "Sidebar"),
            node("AXGroup", 2),
            link(first, "One"),
            link(second, "Two"),
            node("AXButton", 3, "Stop conversation"),
        ])

        #expect(ambiguous.runningConversations == [])
    }

    private func link(_ id: UUID, _ title: String) -> AntigravityScreenItem {
        node("AXLink", 3, title, url: "http://127.0.0.1:59128/c/\(id)")
    }

    private func node(_ role: String, _ depth: Int, _ label: String = "", url: String? = nil) -> AntigravityScreenItem {
        .init(role: role, labels: [label], actionable: role == "AXButton", selected: false,
              depth: depth, url: url.flatMap { URL(string: $0) })
    }
}

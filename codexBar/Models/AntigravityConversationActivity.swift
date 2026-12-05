import Foundation

nonisolated struct AntigravityConversationActivity: Equatable, Identifiable, Sendable {
    enum Phase: Equatable, Sendable { case running, background, ready }
    let id: UUID
    let title: String
    var phase: Phase = .running
}

extension AntigravityScreen {
    private nonisolated static let stopLabels = [
        "Stop", "Stop conversation", "Stop generation", "Stop generating", "Stop response",
        "停止", "停止对话", "停止生成", "停止回复",
    ]
    private nonisolated static let runningLabels = stopLabels + ["Running", "In progress", "进行中", "正在运行"]

    nonisolated var runningConversations: [AntigravityConversationActivity]? {
        guard let web = items.firstIndex(where: { item in
            item.role == "AXWebArea" && item.url.map(Self.isDesktopURL) == true
        }), let origin = items[web].url else { return nil }
        let document = descendants(of: web)
        guard let sidebar = document.first(where: { items[$0].matches(["Sidebar", "侧边栏"]) }) else { return nil }
        let sidebarRows = descendants(of: sidebar)
        let current = Self.conversationID(origin, matching: origin)
        let currentIsRunning = hasRunningComposer(in: document, excluding: sidebarRows)
        var seen = Set<UUID>()

        return sidebarRows.compactMap { index in
            let link = items[index]
            guard link.role == "AXLink", let url = link.url,
                  let id = Self.conversationID(url, matching: origin),
                  let title = link.labels.first, !title.isEmpty else { return nil }
            let runsInSidebar = parent(of: index).map { row in
                row != sidebar && rowIsRunning(row, origin: origin)
            } ?? false
            guard runsInSidebar || (id == current && currentIsRunning), seen.insert(id).inserted else { return nil }
            return AntigravityConversationActivity(id: id, title: title)
        }
    }

    private nonisolated func rowIsRunning(_ row: Int, origin: URL) -> Bool {
        let children = descendants(of: row)
        let links = children.filter { index in
            items[index].role == "AXLink" && items[index].url.flatMap { Self.conversationID($0, matching: origin) } != nil
        }
        guard links.count == 1 else { return false }
        return items[row].matches(Self.runningLabels) || children.contains { index in
            let item = items[index]
            return ["AXButton", "AXImage", "AXProgressIndicator"].contains(item.role) && item.matches(Self.runningLabels)
        }
    }

    private nonisolated func hasRunningComposer(in document: Range<Int>, excluding sidebar: Range<Int>) -> Bool {
        let inputs = document.filter { index in
            let item = items[index]
            return !sidebar.contains(index) && ["AXTextArea", "AXTextField"].contains(item.role)
                && item.matches(["Message input", "消息输入", "消息输入框"])
        }
        guard inputs.count == 1, let input = inputs.first, let group = parent(of: input) else { return false }
        return [group, parent(of: group)].compactMap { $0 }.contains { container in
            let controls = descendants(of: container)
            guard !controls.contains(sidebar.lowerBound) else { return false }
            return controls.contains { index in
                items[index].role == "AXButton" && items[index].matches(Self.stopLabels + ["Cancel (⌃C)", "取消 (⌃C)", "取消（⌃C）"])
            }
        }
    }

    private nonisolated func parent(of index: Int) -> Int? {
        items.indices[..<index].last { items[$0].depth < items[index].depth }
    }

    private nonisolated func descendants(of index: Int) -> Range<Int> {
        let start = index + 1
        return start..<(items.indices[start...].first { items[$0].depth <= items[index].depth } ?? items.endIndex)
    }

    nonisolated static func focusedConversationID(at url: URL) -> UUID? {
        guard isDesktopURL(url),
              URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .contains(where: { $0.name == "settingsOpen" && $0.value == "true" }) != true else { return nil }
        return conversationID(url, matching: url)
    }

    nonisolated static func isDesktopURL(_ url: URL) -> Bool {
        (url.scheme == "http" || url.scheme == "https") && ["localhost", "127.0.0.1", "::1", "[::1]"].contains(url.host ?? "")
    }

    private nonisolated static func conversationID(_ url: URL, matching origin: URL) -> UUID? {
        guard url.scheme == origin.scheme, url.host == origin.host, url.port == origin.port else { return nil }
        let parts = url.path.split(separator: "/")
        guard parts.count == 2, parts.first == "c" else { return nil }
        return UUID(uuidString: String(parts[1]))
    }
}

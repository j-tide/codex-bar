import Combine
import CryptoKit
import Foundation
import UserNotifications

@MainActor
final class AntigravityTaskCenter: ObservableObject {
    static let shared = AntigravityTaskCenter()

    @Published private(set) var items: [AntigravityConversationActivity] = []
    @Published private(set) var loadError: String?
    @Published private(set) var needsAccessibilityPermission = false
    @Published private(set) var sidebarUnavailable = false
    @Published private(set) var hasLoadedOnce = false

    private var pollTask: Task<Void, Never>?
    private var accountCancellable: AnyCancellable?
    private var notifiedEventKeys: Set<String> = []
    private let pollInterval: Duration

    init(pollInterval: Duration = .seconds(4)) {
        self.pollInterval = pollInterval
    }

    var runningCount: Int { items.filter { $0.phase == .running || $0.phase == .background }.count }
    var readyCount: Int { items.filter { $0.phase == .ready }.count }
    var hasAnyActivity: Bool { !items.isEmpty }

    var aggregateLight: CodexSessionLight {
        if runningCount > 0 { return .running }
        if readyCount > 0 { return .ready }
        return .offline
    }

    var taskSnapshot: TaskCenterSnapshot {
        let now = Date()
        let records: [TaskActivityRecord] = items.map { item in
            let state: TaskActivityState = item.phase == .ready ? .ready : .running
            let key = item.id.uuidString
            return TaskActivityRecord(
                taskKey: key,
                eventKey: "antigravity:\(key):\(state.rawValue)",
                state: state,
                phase: .processing,
                projectName: item.title.isEmpty ? (L.zh ? "新对话" : "New conversation") : item.title,
                updatedAt: now,
                source: "antigravity"
            )
        }
        return TaskCenterSnapshot(records: records, now: now)
    }

    var tooltipSummary: String {
        if runningCount > 0 {
            return L.taskStatusSummary(needsAttention: 0, running: runningCount)
        }
        if readyCount > 0 {
            return L.zh ? "\(readyCount) 个任务已完成待查看" : "\(readyCount) completed awaiting review"
        }
        return L.taskStatusSummary(needsAttention: 0, running: 0)
    }

    func start() {
        guard pollTask == nil else { return }
        accountCancellable = AntigravityStore.shared.$verified
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.refreshOnce()
                }
            }
        pollTask = Task { [weak self, pollInterval] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshOnce()
                do { try await Task.sleep(for: pollInterval) } catch { return }
            }
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        accountCancellable?.cancel()
        accountCancellable = nil
    }

    func refreshOnce() async {
        let store = AntigravityStore.shared
        guard store.login == .idle, let account = store.currentAccount?.identity else {
            items = []
            loadError = nil
            needsAccessibilityPermission = false
            sidebarUnavailable = false
            return
        }
        do {
            let snapshot = try await AntigravityDesktopAccess.shared.activitySnapshot(for: account)
            hasLoadedOnce = true
            needsAccessibilityPermission = false
            loadError = nil
            if let snapshot {
                sidebarUnavailable = false
                items = snapshot.items
                dispatchCompletionNotifications(for: snapshot.completedEvents)
            } else {
                sidebarUnavailable = true
                items = []
            }
        } catch NativeAntigravityError.accessibility {
            hasLoadedOnce = true
            needsAccessibilityPermission = true
            sidebarUnavailable = false
            loadError = nil
            items = []
        } catch {
            hasLoadedOnce = true
            needsAccessibilityPermission = false
            sidebarUnavailable = false
            loadError = error.localizedDescription
            items = []
        }
    }

    func markRead(_ id: UUID) {
        items.removeAll { $0.id == id && $0.phase == .ready }
        Task {
            await AntigravityDesktopAccess.shared.markActivityRead(id)
        }
    }

    func openConversation(_ item: AntigravityConversationActivity) {
        if item.phase == .ready {
            markRead(item.id)
        }
        AntigravityApplicationActivator.activate()
    }

    private func dispatchCompletionNotifications(for completedEvents: [UUID: Int64]) {
        guard TaskNotificationService.shared.isEnabled, !completedEvents.isEmpty else { return }
        for (id, modifiedTime) in completedEvents {
            let rawKey = "antigravity:\(id.uuidString):\(modifiedTime)"
            let digest = SHA256.hash(data: Data(rawKey.utf8)).map { String(format: "%02x", $0) }.joined()
            guard notifiedEventKeys.insert(digest).inserted else { continue }
            let content = UNMutableNotificationContent()
            content.title = L.taskCompletedNotificationTitle
            content.body = L.taskCompletedNotificationBody
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: SystemTaskNotificationClient.identifierPrefix + "ag-" + digest,
                content: content,
                trigger: nil
            )
            NotificationBridge.shared.add(request, route: "antigravity-task") { _ in }
        }
    }
}

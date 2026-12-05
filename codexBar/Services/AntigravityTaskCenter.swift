import AppKit
import Combine
import CryptoKit
import Foundation
import UserNotifications

@MainActor
final class AntigravityTaskCenter: ObservableObject {
    typealias SnapshotReader = (AntigravityLoginIdentity) async throws -> AntigravityActivitySnapshot?
    typealias NotificationSender = (UNNotificationRequest, @escaping (Error?) -> Void) -> Void
    static let shared = AntigravityTaskCenter()

    @Published private(set) var items: [AntigravityConversationActivity] = []
    @Published private(set) var loadError: String?
    @Published private(set) var needsAccessibilityPermission = false
    @Published private(set) var sidebarUnavailable = false
    @Published private(set) var hasLoadedOnce = false

    private var pollTask: Task<Void, Never>?
    private var accountCancellable: AnyCancellable?
    private var activationCancellable: AnyCancellable?
    private var displayedAccount: AntigravityLoginIdentity?
    private var refreshSequence = 0
    private var notifiedEventKeys: Set<String> = []
    private var deliveryAttempts: [String: Int] = [:]
    private let pollInterval: Duration
    private let store: AntigravityStore
    private let readSnapshot: SnapshotReader
    private let notificationsEnabled: @MainActor () -> Bool
    private let sendNotification: NotificationSender

    init(pollInterval: Duration = .seconds(4),
         store: AntigravityStore = .shared,
         readSnapshot: @escaping SnapshotReader = { try await AntigravityDesktopAccess.shared.activitySnapshot(for: $0) },
         notificationsEnabled: @escaping @MainActor () -> Bool = { TaskNotificationService.shared.isEnabled },
         sendNotification: @escaping NotificationSender = { request, completion in
             NotificationBridge.shared.add(request, route: "antigravity-task", completion: completion)
         }) {
        self.pollInterval = pollInterval
        self.store = store
        self.readSnapshot = readSnapshot
        self.notificationsEnabled = notificationsEnabled
        self.sendNotification = sendNotification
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
        accountCancellable = store.$verified
            .combineLatest(store.$login)
            .map { identity, login in login == .idle ? identity : nil }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.pollTask != nil else { return }
                    await self.refreshOnce()
                }
            }
        activationCancellable = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didActivateApplicationNotification)
            .filter {
                let app = $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                return app?.bundleIdentifier == "com.google.antigravity"
            }
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.pollTask != nil else { return }
                    await self.refreshOnce()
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
        activationCancellable?.cancel()
        activationCancellable = nil
        refreshSequence &+= 1
    }

    func refreshOnce() async {
        guard !Task.isCancelled else { return }
        let account = activityAccount
        refreshSequence &+= 1
        let sequence = refreshSequence
        if displayedAccount != account {
            displayedAccount = account
            items = []
            loadError = nil
            needsAccessibilityPermission = false
            sidebarUnavailable = false
            hasLoadedOnce = false
        }
        guard let account else { return }
        let result: Result<AntigravityActivitySnapshot?, Error>
        do {
            result = .success(try await readSnapshot(account))
        } catch {
            result = .failure(error)
        }
        guard !Task.isCancelled, sequence == refreshSequence, activityAccount == account else { return }
        hasLoadedOnce = true
        switch result {
        case .success(let snapshot):
            needsAccessibilityPermission = false
            loadError = nil
            sidebarUnavailable = snapshot == nil
            items = snapshot?.items ?? []
            dispatchCompletionNotifications(for: snapshot?.completedEvents ?? [:])
        case .failure(let error):
            let needsPermission = error as? NativeAntigravityError == .accessibility
            needsAccessibilityPermission = needsPermission
            sidebarUnavailable = false
            loadError = needsPermission ? nil : error.localizedDescription
            items = []
        }
    }

    private var activityAccount: AntigravityLoginIdentity? {
        store.login == .idle ? store.currentAccount?.identity : nil
    }

    func markRead(_ id: UUID) {
        refreshSequence &+= 1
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
        let keys = Set(completedEvents.map { id, modifiedTime in
            let rawKey = "antigravity:\(id.uuidString):\(modifiedTime)"
            return SHA256.hash(data: Data(rawKey.utf8)).map { String(format: "%02x", $0) }.joined()
        })
        deliveryAttempts = deliveryAttempts.filter { keys.contains($0.key) }
        guard notificationsEnabled() else { return }
        for digest in keys {
            guard deliveryAttempts[digest, default: 0] < 3,
                  notifiedEventKeys.insert(digest).inserted else { continue }
            deliveryAttempts[digest, default: 0] += 1
            let content = UNMutableNotificationContent()
            content.title = L.taskCompletedNotificationTitle
            content.body = L.taskCompletedNotificationBody
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: SystemTaskNotificationClient.identifierPrefix + "ag-" + digest,
                content: content,
                trigger: nil
            )
            sendNotification(request) { [weak self] error in
                Task { @MainActor in
                    guard let self else { return }
                    if error == nil {
                        self.deliveryAttempts.removeValue(forKey: digest)
                    } else {
                        self.notifiedEventKeys.remove(digest)
                    }
                }
            }
        }
    }
}

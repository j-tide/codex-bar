import AppKit
import Combine
import Foundation

@MainActor
final class AntigravityDesktopSwitch: ObservableObject {
    enum State: Equatable { case idle, sending(String), waiting(String), rejected(String) }
    static let shared = AntigravityDesktopSwitch()
    @Published private(set) var state: State = .idle
    struct Confirmation {
        let id: String
        let date: Date
        let connection: UInt64
        let selection: UInt64
        let port: Int
    }
    @Published private(set) var confirmation: Confirmation?
    private var lifecycle: AnyCancellable?
    private(set) var connectionRevision: UInt64?
    private let desktopOwnsPort: (Int) async -> Bool
    private let perform: (AntigravityToolsClient, String) async throws -> Void

    init(desktopOwnsPort: @escaping (Int) async -> Bool = AntigravityDesktopSwitch.verifyListener,
         perform: @escaping (AntigravityToolsClient, String) async throws -> Void = { client, accountID in
             let data = try JSONEncoder().encode(["accountId": accountID, "targetIde": "classic"])
             _ = try await client.data(["accounts", "switch"], body: data, timeout: 90)
         }) {
        self.desktopOwnsPort = desktopOwnsPort
        self.perform = perform
        let center = NSWorkspace.shared.notificationCenter
        lifecycle = Publishers.Merge(center.publisher(for: NSWorkspace.didLaunchApplicationNotification),
                                     center.publisher(for: NSWorkspace.didTerminateApplicationNotification))
            .filter { ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == "com.google.antigravity" }
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.confirmation = nil }
    }

    func visibleState(in store: AntigravityStore) -> State {
        connectionRevision == store.revision && store.enabled ? state : .idle
    }

    func confirmedAccount(in store: AntigravityStore) -> AntigravityAccount? {
        if case .sending = visibleState(in: store) { return nil }
        guard let confirmation, store.enabled, confirmation.port == store.port,
              confirmation.connection == store.revision, confirmation.selection == store.selectionRevision else { return nil }
        return store.directory?.account(confirmation.id)
    }

    func confirmFromDesktop(_ id: String, in store: AntigravityStore, at date: Date = Date()) {
        guard store.enabled, store.directory?.account(id) != nil else { return }
        if case .sending = visibleState(in: store) { return }
        connectionRevision = store.revision
        confirmation = Confirmation(id: id, date: date, connection: store.revision, selection: store.selectionRevision, port: store.port)
        state = .idle
    }

    func select(_ id: String, in store: AntigravityStore) async {
        switch visibleState(in: store) {
        case .sending, .waiting: return
        default: break
        }
        guard store.enabled, store.directory?.account(id)?.canSelect == true else { return }
        let revision = store.revision
        connectionRevision = revision
        state = .sending(id)
        guard await desktopOwnsPort(store.port) else {
            if store.revision == revision {
                state = .rejected(L.zh ? "请在桌面版 Antigravity Tools 中切换。当前端口的桌面进程无法核实。" : "Switch in the desktop Tools app. Its ownership of this port could not be verified.")
            }
            return
        }
        guard store.revision == revision, store.enabled else { return }
        store.invalidateQuotaRead()
        do {
            try await perform(store.configuredClient(), id)
            guard store.revision == revision, store.enabled else { return }
            confirmation = nil
            state = .waiting(id)
        } catch {
            guard store.revision == revision, store.enabled else { return }
            switch error as? AntigravityToolsError {
            case .unauthorized, .busy, .invalidConnection: state = .rejected(error.localizedDescription)
            case .http(let code) where (400...499).contains(code): state = .rejected(error.localizedDescription)
            default:
                confirmation = nil
                state = .waiting(id)
            }
        }
        if case .waiting = state {
            store.invalidateQuotaRead()
            await store.refresh(includeLiveQuota: false)
        }
    }

    private static func verifyListener(_ port: Int) async -> Bool {
        let processes = NSRunningApplication.runningApplications(withBundleIdentifier: "com.lbjlaq.antigravity-tools").map(\.processIdentifier)
        return await ownsListener(port: port, processes: processes)
    }

    nonisolated static func ownsListener(port: Int, processes: [pid_t]) async -> Bool {
        guard !processes.isEmpty else { return false }
        return await Task.detached(priority: .utility) {
            let probe = Process()
            probe.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
            probe.arguments = ["-nP", "-a", "-p", processes.map(String.init).joined(separator: ","), "-iTCP:\(port)", "-sTCP:LISTEN", "-Fp"]
            let pipe = Pipe()
            probe.standardOutput = pipe
            probe.standardError = FileHandle.nullDevice
            do { try probe.run() } catch { return false }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            probe.waitUntilExit()
            guard probe.terminationStatus == 0 else { return false }
            let listeners = Set(String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init))
            return processes.contains { listeners.contains("p\($0)") }
        }.value
    }
}

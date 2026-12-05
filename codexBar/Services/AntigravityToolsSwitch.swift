import AppKit
import Darwin
import Foundation

nonisolated enum AntigravityToolsSwitchError: LocalizedError, Equatable {
    case toolsMissing, accountListUnavailable, accountUnavailable, switchUnconfirmed, serviceReloadFailed, desktopConfirmationTimedOut

    var errorDescription: String? {
        switch self {
        case .toolsMissing:
            L.zh ? "直接切号需要安装 Antigravity Tools。" : "Install Antigravity Tools to switch accounts directly."
        case .accountListUnavailable:
            L.zh ? "读不到 Antigravity Tools 的账号列表。" : "Could not read the Antigravity Tools account list."
        case .accountUnavailable:
            L.zh ? "此账号在 Antigravity Tools 中不可用。请在 Tools 中添加或重新授权该账号。"
                : "This account is unavailable in Antigravity Tools. Add or reauthorize it there."
        case .switchUnconfirmed:
            L.zh ? "Antigravity Tools 未能确认切换到目标账号，请在 Tools 中检查授权状态。"
                : "Antigravity Tools could not confirm the switch. Check this account in Tools."
        case .serviceReloadFailed:
            L.zh ? "目标账号已保存，但 Antigravity 后台服务未能重新加载。请在桌面核对当前账号。"
                : "The account was saved, but the Antigravity background service could not reload. Check the desktop account."
        case .desktopConfirmationTimedOut:
            L.zh ? "Antigravity 桌面尚未确认已登录目标账号。请查看桌面的当前账号后刷新。"
                : "Antigravity desktop has not confirmed the target account. Check the desktop account and refresh."
        }
    }
}

@MainActor
enum AntigravityToolsSwitch {
    private static let toolsIdentifier = "com.lbjlaq.antigravity-tools"
    private static let desktopIdentifier = "com.google.antigravity"

    static func switchAccount(to identity: AntigravityLoginIdentity) async throws {
        let program = try executable()
        let index = try? Data(contentsOf: accountIndexURL())
        guard let index else { throw AntigravityToolsSwitchError.accountListUnavailable }
        let accountID = try accountID(for: identity, in: index)
        let desktop = NSRunningApplication.runningApplications(withBundleIdentifier: desktopIdentifier)
            .first { !$0.isTerminated }
        let languageServer = desktop.flatMap { languageServerPID(of: $0) }

        do {
            try await run(program, arguments: ["switch", accountID, "--target", "classic"], timeout: 75)
        } catch {
            throw AntigravityToolsSwitchError.switchUnconfirmed
        }

        // The Tools service reloads the worker itself. When the CLI runs offline,
        // let the desktop replace only the worker that predates the credential write.
        if let desktop, let languageServer, languageServerPID(of: desktop) == languageServer,
           kill(languageServer, SIGTERM) != 0, errno != ESRCH {
            throw AntigravityToolsSwitchError.serviceReloadFailed
        }
    }

    private static func executable() throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let apps = [URL(fileURLWithPath: "/Applications/Antigravity Tools.app"),
                    home.appendingPathComponent("Applications/Antigravity Tools.app")]
        for app in apps {
            guard let bundle = Bundle(url: app), bundle.bundleIdentifier == toolsIdentifier,
                  let executable = bundle.executableURL, FileManager.default.isExecutableFile(atPath: executable.path) else { continue }
            return executable
        }
        throw AntigravityToolsSwitchError.toolsMissing
    }

    private static func accountIndexURL() -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let environment = ProcessInfo.processInfo.environment
        let pointer = environment["ABV_DATA_DIR_POINTER_FILE"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".antigravity_tools_location")
        let savedDirectory = try? String(contentsOf: pointer, encoding: .utf8)
        for path in [environment["ABV_DATA_DIR"], savedDirectory].compactMap({ $0 }) {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return URL(fileURLWithPath: NSString(string: trimmed).expandingTildeInPath)
                    .appendingPathComponent("accounts.json")
            }
        }
        return home.appendingPathComponent(".antigravity_tools/accounts.json")
    }

    static func accountID(for identity: AntigravityLoginIdentity, in data: Data) throws -> String {
        struct Index: Decodable {
            struct Account: Decodable {
                let id: String
                let email: String
                let disabled: Bool?
            }
            let accounts: [Account]
        }
        guard let index = try? JSONDecoder().decode(Index.self, from: data) else {
            throw AntigravityToolsSwitchError.accountListUnavailable
        }
        let matches = index.accounts.filter { AntigravityLoginIdentity($0.email) == identity }
        guard matches.count == 1, let account = matches.first, account.disabled != true,
              UUID(uuidString: account.id) != nil else { throw AntigravityToolsSwitchError.accountUnavailable }
        // The CLI also accepts fuzzy names and numeric positions. Pass the exact ID from its index.
        return account.id
    }

    private static func languageServerPID(of desktop: NSRunningApplication) -> pid_t? {
        guard !desktop.isTerminated, let bundle = desktop.bundleURL else { return nil }
        let parent = desktop.processIdentifier
        let childCount = proc_listchildpids(parent, nil, 0)
        guard childCount > 0 else { return nil }
        var children = [pid_t](repeating: 0, count: Int(childCount) + 8)
        let count = children.withUnsafeMutableBytes {
            proc_listchildpids(parent, $0.baseAddress, Int32($0.count))
        }
        guard count > 0, count < children.count else { return nil }
        let matches = children.prefix(Int(count)).filter { AntigravityDesktopAccess.isLanguageServer($0, in: bundle) }
        return matches.count == 1 ? matches.first : nil
    }

    private static func run(_ program: URL, arguments: [String], timeout: TimeInterval) async throws {
        try await Task.detached(priority: .utility) {
            try runSynchronously(program, arguments: arguments, timeout: timeout)
        }.value
    }

    private nonisolated static func runSynchronously(_ program: URL, arguments: [String], timeout: TimeInterval) throws {
        let process = Process()
        process.executableURL = program
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        if finished.wait(timeout: .now() + timeout) == .timedOut {
            if process.isRunning { process.terminate() }
            if finished.wait(timeout: .now() + 1) == .timedOut, process.isRunning {
                kill(process.processIdentifier, SIGKILL)
                _ = finished.wait(timeout: .now() + 1)
            }
            throw AntigravityToolsSwitchError.switchUnconfirmed
        }
        guard process.terminationStatus == 0 else { throw AntigravityToolsSwitchError.switchUnconfirmed }
    }
}

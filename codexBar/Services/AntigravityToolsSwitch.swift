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

nonisolated enum AntigravityRefreshTokenImportError: LocalizedError {
    case noTokens, inProgress, toolsMissing, toolsFailed, noAccountsVerified

    var errorDescription: String? {
        switch self {
        case .noTokens:
            L.zh ? "未找到以 1// 开头的 Antigravity Refresh Token。" : "No Antigravity refresh token starting with 1// was found."
        case .inProgress:
            L.zh ? "正在导入 Refresh Token。" : "Refresh token import is already in progress."
        case .toolsMissing:
            L.zh ? "导入 Refresh Token 需要安装 Antigravity Tools。" : "Install Antigravity Tools to import refresh tokens."
        case .toolsFailed:
            L.zh ? "Antigravity Tools 导入未完成。请检查 Tools 版本和网络后重试。" : "Antigravity Tools could not complete the import. Check the Tools version and connection, then try again."
        case .noAccountsVerified:
            L.zh ? "未能验证任何 Refresh Token。请检查凭证和网络连接后重试。" : "No refresh tokens could be verified. Check the credentials and connection, then try again."
        }
    }
}

nonisolated enum AntigravityRefreshTokenInput {
    static func tokens(in text: String) -> [String] {
        // Let the JSON parser handle escaped slash and Unicode sequences before extracting tokens.
        let normalized: String
        if let json = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed),
           let data = try? JSONSerialization.data(withJSONObject: json, options: [.fragmentsAllowed, .withoutEscapingSlashes, .sortedKeys]) {
            normalized = String(decoding: data, as: UTF8.self)
        } else {
            normalized = text
        }
        var seen = Set<String>()
        return normalized.matches(of: /(?:^|[^A-Za-z0-9_\/-])(1\/\/[A-Za-z0-9_-]+)/).compactMap { match in
            let token = String(match.output.1)
            return seen.insert(token).inserted ? token : nil
        }
    }
}

@MainActor
enum AntigravityToolsSwitch {
    private static let toolsIdentifier = "com.lbjlaq.antigravity-tools"
    private static let desktopIdentifier = "com.google.antigravity"

    private struct AccountIndex: Decodable {
        struct Account: Decodable {
            let id: String
            let email: String
            let disabled: Bool?
        }
        let accounts: [Account]
    }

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
        guard let index = try? JSONDecoder().decode(AccountIndex.self, from: data) else {
            throw AntigravityToolsSwitchError.accountListUnavailable
        }
        let matches = index.accounts.filter { AntigravityLoginIdentity($0.email) == identity }
        guard matches.count == 1, let account = matches.first, account.disabled != true,
              UUID(uuidString: account.id) != nil else { throw AntigravityToolsSwitchError.accountUnavailable }
        // The CLI also accepts fuzzy names and numeric positions. Pass the exact ID from its index.
        return account.id
    }

    static func importRefreshTokens(_ tokens: [String]) async throws -> (accounts: Data, verifiedCount: Int) {
        let program = try? executable()
        guard let program else { throw AntigravityRefreshTokenImportError.toolsMissing }
        return try await importRefreshTokens(tokens, executable: program)
    }

    static func importRefreshTokens(_ tokens: [String], executable program: URL) async throws
        -> (accounts: Data, verifiedCount: Int) {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory.appendingPathComponent("gauge-antigravity-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fileManager.removeItem(at: directory) }

        let input = directory.appendingPathComponent("import.json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        try encoder.encode(tokens.map { ["refresh_token": $0] }).write(to: input, options: .atomic)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: input.path)
        let environment = ProcessInfo.processInfo.environment.merging([
            "ABV_DATA_DIR": directory.path,
            "ABV_DATA_DIR_POINTER_FILE": directory.appendingPathComponent("data-location").path,
            "ABV_SILENT_MODE": "1",
        ]) { _, isolated in isolated }
        do {
            let timeout = 120 * max(1, ceil(Double(tokens.count) / 6))
            try await run(program, arguments: ["import", input.path], timeout: timeout, environment: environment, directory: directory)
        } catch {
            throw AntigravityRefreshTokenImportError.toolsFailed
        }
        try Task.checkCancellation()

        // The CLI reports partial failures with a successful exit. Read only its committed account index.
        let indexURL = directory.appendingPathComponent("accounts.json")
        guard let indexData = try? Data(contentsOf: indexURL),
              let index = try? JSONDecoder().decode(AccountIndex.self, from: indexData) else {
            throw AntigravityRefreshTokenImportError.noAccountsVerified
        }
        let requested = Set(tokens)
        let accountsDirectory = directory.appendingPathComponent("accounts", isDirectory: true)
        var verified: [String: [String: Any]] = [:]
        for account in index.accounts where UUID(uuidString: account.id) != nil {
            let file = accountsDirectory.appendingPathComponent(account.id).appendingPathExtension("json")
            guard let data = try? Data(contentsOf: file),
                  let row = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let email = row["email"] as? String, let identity = AntigravityLoginIdentity(email),
                  identity == AntigravityLoginIdentity(account.email),
                  let token = row["token"] as? [String: Any],
                  let refreshToken = token["refresh_token"] as? String, requested.contains(refreshToken) else {
                continue
            }
            verified[refreshToken] = row
        }
        guard !verified.isEmpty else { throw AntigravityRefreshTokenImportError.noAccountsVerified }
        return (try JSONSerialization.data(withJSONObject: tokens.compactMap { verified[$0] }), verified.count)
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
        let matches = children.prefix(Int(count)).filter { AntigravityLanguageServer.matches($0, in: bundle) }
        return matches.count == 1 ? matches.first : nil
    }

    private static func run(_ program: URL, arguments: [String], timeout: TimeInterval,
                            environment: [String: String]? = nil, directory: URL? = nil) async throws {
        try await Task.detached(priority: .utility) {
            try runSynchronously(program, arguments: arguments, timeout: timeout, environment: environment, directory: directory)
        }.value
    }

    private nonisolated static func runSynchronously(_ program: URL, arguments: [String], timeout: TimeInterval,
                                                    environment: [String: String]?, directory: URL?) throws {
        let process = Process()
        process.executableURL = program
        process.arguments = arguments
        if let environment { process.environment = environment }
        if let directory { process.currentDirectoryURL = directory }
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

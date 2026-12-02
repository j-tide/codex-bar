import Darwin
import Foundation

nonisolated protocol AntigravityQuotaSource: Sendable {
    func read(expected: AntigravityLoginIdentity, openDesktop: Bool) async throws -> AntigravityQuotaObservation
}

actor AntigravityQuotaReader: AntigravityQuotaSource {
    static let shared = AntigravityQuotaReader()
    private let desktop: AntigravityDesktopAccess
    private let execute: @Sendable () async throws -> Data

    init(desktop: AntigravityDesktopAccess = .shared, execute: @escaping @Sendable () async throws -> Data = OfficialUsageCommand.run) {
        self.desktop = desktop
        self.execute = execute
    }

    func read(expected: AntigravityLoginIdentity, openDesktop: Bool) async throws -> AntigravityQuotaObservation {
        if openDesktop {
            guard try await desktop.observe(interactive: true) == .signedIn(expected) else {
                throw AntigravityQuotaReadError.mismatchedAccount
            }
            let models = try await desktop.visibleModels(open: true)
            let observed = Date()
            guard models.modelQuotaVisible else { throw AntigravityQuotaReadError.unavailable }
            let report = try AntigravityNativeQuota.display(models.items.flatMap { $0.labels.uniquedValues },
                sampled: observed, expected: expected.email, verifiedDesktopAccount: expected.email)
            guard try await desktop.observe(interactive: true) == .signedIn(expected) else {
                throw AntigravityQuotaReadError.mismatchedAccount
            }
            return report
        }
        let bytes = try await execute()
        try Task.checkCancellation()
        let date = Date()
        if bytes.first == 123 { return try AntigravityNativeQuota.statusLine(bytes, sampled: date, expected: expected.email) }
        return try AntigravityNativeQuota.display([String(decoding: bytes, as: UTF8.self)], sampled: date, expected: expected.email)
    }
}

private extension Array where Element == String {
    nonisolated var uniquedValues: [String] {
        var found = Set<String>()
        return filter { found.insert($0).inserted }
    }
}

nonisolated enum OfficialUsageCommand {
    static func run() async throws -> Data {
        try Task.checkCancellation()
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        let candidates = [home.appendingPathComponent(".local/bin/agy"), home.appendingPathComponent(".antigravity/bin/agy"),
                          home.appendingPathComponent(".local/share/agy/bin/agy"),
                          URL(fileURLWithPath: "/opt/homebrew/bin/agy"), URL(fileURLWithPath: "/usr/local/bin/agy")]
        guard let program = candidates.first(where: { files.isExecutableFile(atPath: $0.path) }) else {
            throw AntigravityQuotaReadError.missingCLI
        }
        let invocation = Invocation(program: program)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    do { continuation.resume(returning: try invocation.run()) }
                    catch { continuation.resume(throwing: error) }
                }
            }
        } onCancel: { invocation.cancel() }
    }

    private final class Invocation: @unchecked Sendable {
        let program: URL
        private let process = Process()
        private let lock = NSLock()
        private var cancelled = false
        init(program: URL) { self.program = program }

        func cancel() {
            lock.lock()
            cancelled = true
            let id = process.isRunning ? process.processIdentifier : 0
            lock.unlock()
            if id > 0 { kill(id, SIGTERM) }
        }
        private var isCancelled: Bool { lock.withLock { cancelled } }
        func run() throws -> Data {
            try Task.checkCancellation()
            process.executableURL = program
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("codexbar-usage-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var arguments = ["--print-timeout", "12s", "--print", "/usage"]
            if Bundle.main.bundleURL.pathExtension == "app", let binary = Bundle.main.executableURL {
                let line = ["type": "command", "command": AntigravityQuotaCapture.command(for: binary, directory: directory)]
                let settings = try JSONEncoder().encode(["statusLine": line])
                arguments.insert(contentsOf: ["--settings", String(decoding: settings, as: UTF8.self)], at: 0)
            }
            process.arguments = arguments
            defer { try? FileManager.default.removeItem(at: directory) }
            process.currentDirectoryURL = directory
            process.standardInput = FileHandle.nullDevice
            var environment = ProcessInfo.processInfo.environment
            environment["NO_COLOR"] = "1"
            environment["BROWSER"] = "/usr/bin/false"
            process.environment = environment
            let output = Pipe(), diagnostics = Pipe()
            process.standardOutput = output
            process.standardError = diagnostics
            let completion = DispatchSemaphore(value: 0)
            process.terminationHandler = { _ in completion.signal() }
            try lock.withLock {
                if cancelled { throw CancellationError() }
                try process.run()
            }
            defer {
                if process.isRunning { process.terminate(); if completion.wait(timeout: .now()+0.3) == .timedOut, process.isRunning { kill(process.processIdentifier,SIGKILL) } }
            }
            let stdout = output.fileHandleForReading.fileDescriptor
            let stderr = diagnostics.fileHandleForReading.fileDescriptor
            for descriptor in [stdout,stderr] {
                let flags = fcntl(descriptor,F_GETFL)
                guard flags >= 0, fcntl(descriptor,F_SETFL,flags | O_NONBLOCK) >= 0 else { throw AntigravityQuotaReadError.unavailable }
            }
            var data = Data(), errorTail = Data()
            var buffer = [UInt8](repeating: 0, count: 8192)
            let deadline = ContinuousClock.now.advanced(by: .seconds(15))
            repeat {
                if isCancelled { throw CancellationError() }
                for descriptor in [stdout,stderr] {
                    while true {
                        let count = Darwin.read(descriptor,&buffer,buffer.count)
                        if count <= 0 { break }
                        if descriptor == stdout {
                            guard data.count + count <= 262144 else { throw AntigravityQuotaReadError.unavailable }
                            data.append(contentsOf: buffer.prefix(count))
                        } else {
                            errorTail.append(contentsOf: buffer.prefix(count))
                            if errorTail.count > 16384 { errorTail.removeFirst(errorTail.count-16384) }
                        }
                    }
                }
                if let projected = try? Data(contentsOf: directory.appendingPathComponent(AntigravityQuotaCapture.filename)), !projected.isEmpty { return projected }
                let message = String(decoding: errorTail, as: UTF8.self).lowercased() + String(decoding: data.suffix(4096), as: UTF8.self).lowercased()
                if message.contains("authentication required") || message.contains("paste the authorization code") || message.contains("please sign in") { throw AntigravityQuotaReadError.needsLogin }
                if !process.isRunning {
                    guard process.terminationStatus == 0, !data.isEmpty else { throw AntigravityQuotaReadError.unavailable }
                    return data
                }
                if ContinuousClock.now >= deadline { break }
                Thread.sleep(forTimeInterval: 0.06)
            } while true
            throw AntigravityQuotaReadError.timedOut
        }
    }
}

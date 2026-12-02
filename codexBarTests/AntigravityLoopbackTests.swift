import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct AntigravityLoopbackTests {
    @Test func twoSwitchesUseTheRealHTTPClientInAnIsolatedDesktop() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let portFile = root.appendingPathComponent("port")
        let script = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tests/antigravity_tools_fixture.py")
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        server.arguments = [script.path, portFile.path]
        try server.run()
        defer { if server.isRunning { server.terminate(); server.waitUntilExit() } }
        let deadline = ContinuousClock.now.advanced(by: .seconds(8))
        while !FileManager.default.fileExists(atPath: portFile.path), server.isRunning, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        let port = try #require(Int(String(contentsOf: portFile, encoding: .utf8)))
        #expect(port != 8045)
        let suite = "tests.isolated-tools.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AntigravityStore(defaults: defaults, cacheURL: nil, readKey: { _ in nil }, saveKey: { _,_ in })
        try await store.connect(port: port, key: "local-fixture")
        let client = try store.configuredClient()
        let unauthorized = try AntigravityToolsClient(port: port, key: "wrong-fixture")
        await #expect(throws: AntigravityToolsError.unauthorized) { try await unauthorized.accounts() }
        #expect(await !AntigravityDesktopSwitch.ownsListener(port: port, processes: [ProcessInfo.processInfo.processIdentifier]))
        let serverPID = server.processIdentifier
        let switcher = AntigravityDesktopSwitch(desktopOwnsPort: { candidate in
            await AntigravityDesktopSwitch.ownsListener(port: candidate, processes: [serverPID])
        })
        struct Desktop: Decodable { let id: String; let switches: Int }
        func desktop() async throws -> Desktop {
            try JSONDecoder().decode(Desktop.self, from: await client.data(["fixture", "desktop"]))
        }
        switcher.confirmFromDesktop(try await desktop().id, in: store)
        for (prior, next) in [("A","B"), ("B","A")] {
            #expect(switcher.confirmedAccount(in: store)?.id == prior)
            await switcher.select(next, in: store)
            #expect(switcher.visibleState(in: store) == .waiting(next))
            #expect(store.directory?.managerAccountID == next)
            #expect(try await desktop().id == prior)
            #expect(switcher.confirmedAccount(in: store) == nil)
            _ = try await client.data(["fixture", "acknowledge"], body: Data("{}".utf8))
            switcher.confirmFromDesktop(try await desktop().id, in: store)
            #expect(switcher.confirmedAccount(in: store)?.id == next)
        }
        #expect(try await desktop().switches == 2)
    }
}

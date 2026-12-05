import Darwin
import Foundation
import SQLite3
import Testing
@testable import codexAppBar

struct AntigravityActivityIndexTests {
    @Test func listUsesExplicitDesktopStateAndLivePresenceForTheVerifiedLogin() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("presence"), withIntermediateDirectories: true)
        var connection: OpaquePointer?
        try #require(sqlite3_open(root.appendingPathComponent("conversation_summaries.db").path, &connection) == SQLITE_OK)
        defer { sqlite3_close(connection) }
        func execute(_ sql: String) throws { try #require(sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK) }
        try execute("""
            CREATE TABLE conversation_summaries (
                conversation_id TEXT, title TEXT, status TEXT, not_fully_idle INTEGER, killed INTEGER,
                parent_conversation_id TEXT, nesting_depth INTEGER, source TEXT, app_data_dir TEXT, last_modified_time INTEGER
            )
            """)
        func add(_ title: String, state: String = "RUNNING", background: Int = 0, killed: Int = 0,
                 parent: String = "", depth: Int = 0, source: String = "", dir: String = "antigravity", time: Int = 1) throws -> UUID {
            let id = UUID()
            try execute("""
                INSERT INTO conversation_summaries VALUES ('\(id)', '\(title)', 'CASCADE_RUN_STATUS_\(state)',
                  \(background), \(killed), '\(parent)', \(depth), '\(source)', '\(dir)', \(time))
                """)
            return id
        }
        let foreground = try add("Running", time: 5)
        let background = try add("Still running a command", state: "IDLE", background: 1)
        let stale = try add("Old runtime", time: 8)
        _ = try add("Completed", state: "IDLE", time: 20)
        _ = try add("Cancelled", state: "CANCELLED", background: 1)
        _ = try add("Killed", killed: 1)
        _ = try add("Delegated", depth: 1)
        _ = try add("Child", parent: foreground.uuidString)
        _ = try add("CLI", source: "CORTEX_TRAJECTORY_SOURCE_CLI")
        _ = try add("IDE", dir: "antigravity-ide")
        let first = try #require(AntigravityLoginIdentity("first@example.test"))
        let next = try #require(AntigravityLoginIdentity("next@example.test"))
        var index = AntigravityActivityIndex()
        var released: Set<UUID> = [stale]
        func live(_ url: URL) -> Bool? {
            UUID(uuidString: url.deletingPathExtension().lastPathComponent).map { !released.contains($0) }
        }
        let items = try index.running(in: root, for: first, desktop: 123, holdsPresence: live)
        #expect(items == [.init(id: foreground, title: "Running"), .init(id: background, title: "Still running a command", phase: .background)])
        let newID = try add("New account")
        #expect(try index.running(in: root, for: next, desktop: 123, holdsPresence: live).map(\.id) == [newID])
        released.insert(foreground)
        #expect(try index.running(in: root, for: first, desktop: 123, holdsPresence: live).map(\.id) == [background])
        try execute("UPDATE conversation_summaries SET status = 'CASCADE_RUN_STATUS_IDLE', not_fully_idle = 0")
        #expect(try index.running(in: root, for: next, desktop: 123, holdsPresence: live).isEmpty)
        let completedSnapshot = try index.snapshot(in: root, for: first, desktop: 123, holdsPresence: live)
        #expect(completedSnapshot.items == [
            .init(id: foreground, title: "Running", phase: .ready),
            .init(id: background, title: "Still running a command", phase: .ready),
        ])
        #expect(completedSnapshot.completedEvents[foreground] == 5)
        _ = try index.snapshot(in: root, for: next, desktop: 123, viewedConversation: { foreground }, holdsPresence: live)
        #expect(try index.snapshot(in: root, for: first, desktop: 123, holdsPresence: live) == completedSnapshot)

        let afterRead = try index.snapshot(in: root, for: first, desktop: 123,
                                           viewedConversation: { foreground }, holdsPresence: live)
        #expect(afterRead.items == [.init(id: background, title: "Still running a command", phase: .ready)])
        #expect(afterRead.completedEvents[foreground] == nil)
        #expect(try index.snapshot(in: root, for: first, desktop: 123, holdsPresence: live) == afterRead)
        index.markRead(background)
        #expect(try index.snapshot(in: root, for: first, desktop: 123, holdsPresence: live).items.isEmpty)

        released.remove(foreground)
        try execute("UPDATE conversation_summaries SET status = 'CASCADE_RUN_STATUS_RUNNING', last_modified_time = 30 WHERE conversation_id = '\(foreground)'")
        _ = try index.snapshot(in: root, for: first, desktop: 123, viewedConversation: { foreground }, holdsPresence: live)
        try execute("UPDATE conversation_summaries SET status = 'CASCADE_RUN_STATUS_IDLE', last_modified_time = 31 WHERE conversation_id = '\(foreground)'")
        let nextCompletion = try index.snapshot(in: root, for: first, desktop: 123, holdsPresence: live)
        #expect(nextCompletion.completedEvents[foreground] == 31)

        try execute("DROP TABLE conversation_summaries")
        #expect(throws: AntigravityActivityIndex.ReadError.unsupported) {
            try index.running(in: root, for: next, desktop: 123, holdsPresence: live)
        }
    }

    @Test func aPresenceFileMustBeOpenInTheDesktopWorker() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let bin = root.appendingPathComponent("Contents/Resources/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let executable = URL(fileURLWithPath: "/bin/cat")
        try FileManager.default.createSymbolicLink(at: bin.appendingPathComponent("language_server"), withDestinationURL: executable)
        let file = root.appendingPathComponent("session.lock")
        try Data().write(to: file)
        #expect(AntigravityActivityIndex.holdsPresence(file, desktopPID: getpid(), bundle: root) == false)
        let worker = Process()
        let input = Pipe()
        let output = try FileHandle(forWritingTo: file)
        defer { try? output.close() }
        worker.executableURL = executable
        worker.standardInput = input
        worker.standardOutput = output
        try worker.run()
        defer { if worker.isRunning { worker.terminate(); worker.waitUntilExit() } }
        #expect(AntigravityActivityIndex.holdsPresence(file, desktopPID: getpid(), bundle: root) == true)
        #expect(AntigravityActivityIndex.holdsPresence(file, desktopPID: getpid(), bundle: bin) == false)
        try input.fileHandleForWriting.close()
        worker.waitUntilExit()
        #expect(AntigravityActivityIndex.holdsPresence(file, desktopPID: getpid(), bundle: root) == false)
    }
}

import Foundation
import SQLite3
import Testing
@testable import codexAppBar

struct AntigravityConversationIndexTests {
    @Test func topLevelTitlesStatusAndTimesComeFromTheLiveDatabase() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("conversation_summaries.db")
        let index = AntigravityConversationIndex(file: file)
        #expect(try await index.recent().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        var handle: OpaquePointer?
        try #require(sqlite3_open(file.path, &handle) == SQLITE_OK)
        let writer = try #require(handle)
        defer { sqlite3_close(writer) }
        try #require(sqlite3_exec(writer, """
            PRAGMA journal_mode=WAL;
            PRAGMA wal_autocheckpoint=0;
            CREATE TABLE conversation_summaries (
                conversation_id TEXT PRIMARY KEY, title TEXT, last_modified_time DATETIME,
                status TEXT, parent_conversation_id TEXT
            );
            INSERT INTO conversation_summaries VALUES
              ('older', ' Older title ', '2026-12-02 15:03:00.123456+08:00', 'CASCADE_RUN_STATUS_IDLE', ''),
              ('newer', 'Recent conversation', '2026-12-02 08:04:00+00:00', 'CASCADE_RUN_STATUS_RUNNING', NULL),
              ('child', 'Internal subagent', '2026-12-05 00:00:00+00:00', 'CASCADE_RUN_STATUS_RUNNING', 'newer'),
              ('unknown', NULL, 'invalid', 'FUTURE_STATUS', '');
            """, nil, nil, nil) == SQLITE_OK)
        let rows = try await index.recent()
        #expect(rows.map(\.id) == ["newer","older","unknown"])
        #expect(rows.map(\.status) == [.running,.idle,nil])
        #expect(rows[1].title == "Older title" && rows[2].title.isEmpty)
        #expect(rows[2].modifiedAt == nil)
        let stamp = try #require(rows[1].modifiedAt)
        let expected = try Date("2026-12-02T07:03:00Z", strategy: .iso8601)
        #expect(abs(stamp.timeIntervalSince(expected) - 0.123) < 0.002)
        #expect(try await index.recent() == rows)
        try #require(sqlite3_exec(writer, "UPDATE conversation_summaries SET title = 'Updated' WHERE conversation_id = 'newer'",nil,nil,nil) == SQLITE_OK)
        #expect(try await index.recent().first?.title == "Updated")
    }

    @MainActor @Test func inaccessibleSchemaHasItsOwnStateAndCanRecover() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("summaries.db")
        try Data("damaged database".utf8).write(to: file)
        let conversations = AntigravityConversations(index: .init(file: file))
        #expect(conversations.state == .loading)
        await conversations.refresh()
        #expect(conversations.state == .unavailable)
        try FileManager.default.removeItem(at: file)
        await conversations.refresh()
        #expect(conversations.state == .ready([]))
    }
}

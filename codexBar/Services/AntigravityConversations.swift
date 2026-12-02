import Combine
import Foundation
import SQLite3

nonisolated struct AntigravityConversation: Equatable, Identifiable, Sendable {
    enum Status: String, Sendable {
        case running = "CASCADE_RUN_STATUS_RUNNING"
        case idle = "CASCADE_RUN_STATUS_IDLE"
    }

    let id: String
    let title: String
    let modifiedAt: Date?
    let status: Status?
}

actor AntigravityConversationIndex {
    private let file: URL
    private struct Revision: Equatable {
        let modified: Date
        let size: UInt64
        let inode: UInt64
    }
    private var cached: (database: Revision, wal: Revision?, rows: [AntigravityConversation])?

    init(file: URL = AntigravityUsageIndex.desktopRoot.deletingLastPathComponent()
        .appendingPathComponent("conversation_summaries.db")) {
        self.file = file
    }

    func recent() throws -> [AntigravityConversation] {
        guard let database = try revision(at: file.path) else { cached = nil; return [] }
        let wal = try revision(at: file.path + "-wal")
        if let cached, cached.database == database, cached.wal == wal { return cached.rows }
        let rows = try query()
        cached = (database, wal, rows)
        return rows
    }

    private func revision(at path: String) throws -> Revision? {
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: path)
            guard let date = attributes[.modificationDate] as? Date,
                  let size = attributes[.size] as? NSNumber, let inode = attributes[.systemFileNumber] as? NSNumber else {
                throw CocoaError(.fileReadUnknown)
            }
            return Revision(modified: date, size: size.uint64Value, inode: inode.uint64Value)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    private func query() throws -> [AntigravityConversation] {
        var connection: OpaquePointer?
        let opened = sqlite3_open_v2(file.path, &connection, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        defer { if let connection { sqlite3_close(connection) } }
        guard opened == SQLITE_OK, let connection else { throw CocoaError(.fileReadUnknown) }
        sqlite3_busy_timeout(connection, 200)
        let sql = """
        SELECT conversation_id, title, (julianday(last_modified_time) - 2440587.5) * 86400 AS modified, status
        FROM conversation_summaries
        WHERE conversation_id <> '' AND (parent_conversation_id IS NULL OR parent_conversation_id = '')
        ORDER BY modified DESC, conversation_id
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(connection, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw CocoaError(.fileReadCorruptFile)
        }
        defer { sqlite3_finalize(statement) }
        var rows: [AntigravityConversation] = []
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW {
            let id = String(cString: sqlite3_column_text(statement, 0))
            let title = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
            let modified = sqlite3_column_type(statement, 2) == SQLITE_NULL ? nil : Date(timeIntervalSince1970: sqlite3_column_double(statement, 2))
            let status = sqlite3_column_text(statement, 3).flatMap { AntigravityConversation.Status(rawValue: String(cString: $0)) }
            rows.append(.init(id: id, title: title.trimmingCharacters(in: .whitespacesAndNewlines), modifiedAt: modified, status: status))
            step = sqlite3_step(statement)
        }
        guard step == SQLITE_DONE else { throw CocoaError(.fileReadUnknown) }
        return rows
    }
}

@MainActor
final class AntigravityConversations: ObservableObject {
    enum State: Equatable { case loading, ready([AntigravityConversation]), unavailable }
    static let shared = AntigravityConversations()
    @Published private(set) var state: State = .loading
    private let index: AntigravityConversationIndex

    init(index: AntigravityConversationIndex = .init()) { self.index = index }

    func refresh() async {
        let next: State
        do { next = .ready(try await index.recent()) } catch { next = .unavailable }
        if !Task.isCancelled, state != next { state = next }
    }
}

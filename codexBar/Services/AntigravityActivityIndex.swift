import Darwin
import Foundation
import SQLite3

/// The desktop stores summaries for old, delegated and CLI conversations alongside live desktop work.
nonisolated struct AntigravityActivityIndex {
    enum ReadError: Error, Equatable { case unsupported, unavailable }

    private var desktopPID: pid_t?
    private var activeOwners: [UUID: AntigravityLoginIdentity] = [:]

    mutating func running(in root: URL, for account: AntigravityLoginIdentity, desktop pid: pid_t,
                          holdsPresence: (URL) -> Bool?) throws -> [AntigravityConversationActivity] {
        let candidates = try Self.readCandidates(in: root)
        if desktopPID != pid {
            activeOwners.removeAll()
            desktopPID = pid
        }
        let presence = root.appendingPathComponent("presence", isDirectory: true)
        if !candidates.isEmpty, !FileManager.default.fileExists(atPath: presence.path) { throw ReadError.unsupported }
        var owners: [UUID: AntigravityLoginIdentity] = [:]
        var result: [AntigravityConversationActivity] = []
        for item in candidates {
            let file = presence.appendingPathComponent(item.id.uuidString.lowercased() + ".lock")
            guard let held = holdsPresence(file) else { throw ReadError.unavailable }
            guard held else { continue }
            // A task already observed on the previous login must not move to the new account during a switch.
            let owner = activeOwners[item.id] ?? account
            owners[item.id] = owner
            if owner == account { result.append(item) }
        }
        activeOwners = owners
        return result
    }

    private static func readCandidates(in root: URL) throws -> [AntigravityConversationActivity] {
        let url = root.appendingPathComponent("conversation_summaries.db")
        guard FileManager.default.fileExists(atPath: url.path) else { throw ReadError.unsupported }
        var db: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil)
        defer { sqlite3_close(db) }
        guard status == SQLITE_OK, let db else { throw ReadError.unavailable }
        sqlite3_busy_timeout(db, 250)
        let sql = """
            SELECT conversation_id, substr(title, 1, 512), status
            FROM conversation_summaries
            WHERE coalesce(killed, 0) = 0 AND coalesce(nesting_depth, 0) = 0
              AND coalesce(parent_conversation_id, '') = ''
              AND coalesce(source, '') IN ('', 'CORTEX_TRAJECTORY_SOURCE_UNSPECIFIED', 'CORTEX_TRAJECTORY_SOURCE_ANTIGRAVITY')
              AND coalesce(app_data_dir, '') IN ('', 'antigravity')
              AND (status = 'CASCADE_RUN_STATUS_RUNNING'
                   OR (status = 'CASCADE_RUN_STATUS_IDLE' AND not_fully_idle = 1))
            ORDER BY last_modified_time DESC, conversation_id
            """
        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        guard prepared == SQLITE_OK else { throw prepared == SQLITE_ERROR ? ReadError.unsupported : ReadError.unavailable }
        var result: [AntigravityConversationActivity] = []
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW {
            if let rawID = sqlite3_column_text(statement, 0), let id = UUID(uuidString: String(cString: rawID)),
               let status = sqlite3_column_text(statement, 2) {
                let title = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
                let background = String(cString: status) == "CASCADE_RUN_STATUS_IDLE"
                result.append(.init(id: id, title: title, phase: background ? .background : .running))
            }
            step = sqlite3_step(statement)
        }
        guard step == SQLITE_DONE else { throw ReadError.unavailable }
        return result
    }

    /// A presence file can outlive its owner. Check the open descriptor of the live desktop's own worker.
    static func holdsPresence(_ file: URL, desktopPID: pid_t, bundle: URL) -> Bool? {
        guard FileManager.default.fileExists(atPath: file.path) else { return false }
        let type = UInt32(PROC_PPID_ONLY), parent = UInt32(desktopPID)
        let flags = UInt32(PROC_LISTPIDSPATH_EXCLUDE_EVTONLY)
        let required = proc_listpidspath(type, parent, file.path, flags, nil, 0)
        guard required >= 0 else { return nil }
        var holders = [pid_t](repeating: 0, count: Int(required) / MemoryLayout<pid_t>.stride + 8)
        var lookupError: Int32 = 0
        let bytes = holders.withUnsafeMutableBytes { buffer in
            errno = 0
            let bytes = proc_listpidspath(type, parent, file.path, flags, buffer.baseAddress, Int32(buffer.count))
            lookupError = errno
            return bytes
        }
        if bytes < 0 {
            // libproc can return -1 without errno when no child holds the file.
            return [0, ENOENT, ESRCH].contains(lookupError) ? false : nil
        }
        let worker = bundle.appendingPathComponent("Contents/Resources/bin/language_server").resolvingSymlinksInPath().path
        return holders.prefix(Int(bytes) / MemoryLayout<pid_t>.stride).contains { pid in
            var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return false }
            return URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath().path == worker
        }
    }
}

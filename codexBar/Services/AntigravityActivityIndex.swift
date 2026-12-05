import Darwin
import Foundation
import SQLite3

nonisolated struct AntigravityActivitySnapshot: Equatable, Sendable {
    let items: [AntigravityConversationActivity]
    let completedEvents: [UUID: Int64]
}

/// The desktop stores summaries for old, delegated and CLI conversations alongside live desktop work.
nonisolated struct AntigravityActivityIndex {
    enum ReadError: Error, Equatable { case unsupported, unavailable }

    private struct SummaryRow {
        let id: UUID
        let title: String
        let status: String
        let notFullyIdle: Int64
        let modifiedTime: Int64

        var isBackground: Bool { status == "CASCADE_RUN_STATUS_IDLE" && notFullyIdle == 1 }
        var isActive: Bool { status == "CASCADE_RUN_STATUS_RUNNING" || isBackground }
    }

    private struct ObservedSession {
        let owner: AntigravityLoginIdentity
        var title: String
    }

    private struct CompletedSession {
        let owner: AntigravityLoginIdentity
        let title: String
        let modifiedTime: Int64
    }

    private var desktopPID: pid_t?
    private var activeOwners: [UUID: AntigravityLoginIdentity] = [:]
    private var observedActive: [UUID: ObservedSession] = [:]
    private var unreadCompleted: [UUID: CompletedSession] = [:]
    private var readTimestamps: [UUID: Int64] = [:]

    mutating func running(in root: URL, for account: AntigravityLoginIdentity, desktop pid: pid_t,
                          holdsPresence: (URL) -> Bool?) throws -> [AntigravityConversationActivity] {
        try snapshot(in: root, for: account, desktop: pid, holdsPresence: holdsPresence)
            .items
            .filter { $0.phase != .ready }
    }

    mutating func snapshot(in root: URL, for account: AntigravityLoginIdentity, desktop pid: pid_t,
                           viewedConversation: () -> UUID? = { nil },
                           holdsPresence: (URL) -> Bool?) throws -> AntigravityActivitySnapshot {
        let rows = try Self.readRows(in: root)
        if desktopPID != pid {
            activeOwners.removeAll()
            observedActive.removeAll()
            desktopPID = pid
        }
        let presence = root.appendingPathComponent("presence", isDirectory: true)
        let hasActiveRows = rows.contains(where: \.isActive)
        if hasActiveRows, !FileManager.default.fileExists(atPath: presence.path) { throw ReadError.unsupported }

        var owners: [UUID: AntigravityLoginIdentity] = [:]
        var nextObserved: [UUID: ObservedSession] = [:]
        var activeItems: [AntigravityConversationActivity] = []
        var rowsByID: [UUID: SummaryRow] = [:]

        for row in rows {
            rowsByID[row.id] = row
            guard row.isActive else { continue }

            let file = presence.appendingPathComponent(row.id.uuidString.lowercased() + ".lock")
            guard let held = holdsPresence(file) else { throw ReadError.unavailable }
            guard held else { continue }
            // A task already observed on the previous login must not move to the new account during a switch.
            let owner = activeOwners[row.id] ?? account
            owners[row.id] = owner
            nextObserved[row.id] = ObservedSession(owner: owner, title: row.title)
            unreadCompleted.removeValue(forKey: row.id)
            if owner == account {
                activeItems.append(.init(id: row.id, title: row.title, phase: row.isBackground ? .background : .running))
            }
        }

        // Promote previously observed active conversations that transitioned cleanly to IDLE into unread ready state.
        for (id, previous) in observedActive where nextObserved[id] == nil {
            guard let row = rowsByID[id] else { continue }
            if row.isActive {
                // The worker can release its presence lock before the summary records completion.
                owners[id] = previous.owner
                nextObserved[id] = previous
                continue
            }
            guard row.status == "CASCADE_RUN_STATUS_IDLE", row.notFullyIdle == 0 else { continue }
            if readTimestamps[id] != row.modifiedTime {
                let title = row.title.isEmpty ? previous.title : row.title
                unreadCompleted[id] = CompletedSession(owner: previous.owner, title: title, modifiedTime: row.modifiedTime)
            }
        }

        // Remove any unread entry whose row disappeared/was killed or whose timestamp was read.
        for id in Array(unreadCompleted.keys) {
            guard let row = rowsByID[id],
                  row.status == "CASCADE_RUN_STATUS_IDLE",
                  row.notFullyIdle == 0,
                  readTimestamps[id] != row.modifiedTime else {
                unreadCompleted.removeValue(forKey: id)
                continue
            }
            if let existing = unreadCompleted[id], existing.modifiedTime != row.modifiedTime {
                let title = row.title.isEmpty ? existing.title : row.title
                unreadCompleted[id] = CompletedSession(owner: existing.owner, title: title, modifiedTime: row.modifiedTime)
            }
        }

        activeOwners = owners
        observedActive = nextObserved

        if unreadCompleted.values.contains(where: { $0.owner == account }),
           let viewed = viewedConversation(), unreadCompleted[viewed]?.owner == account {
            markRead(viewed)
        }
        let readyEntries = unreadCompleted
            .filter { $0.value.owner == account }
            .sorted {
                if $0.value.modifiedTime != $1.value.modifiedTime { return $0.value.modifiedTime > $1.value.modifiedTime }
                return $0.key.uuidString < $1.key.uuidString
            }
        let readyItems = readyEntries.map {
            AntigravityConversationActivity(id: $0.key, title: $0.value.title, phase: .ready)
        }
        let completedEvents = Dictionary(uniqueKeysWithValues: readyEntries.map { ($0.key, $0.value.modifiedTime) })
        return AntigravityActivitySnapshot(items: activeItems + readyItems, completedEvents: completedEvents)
    }

    mutating func markRead(_ id: UUID) {
        if let completed = unreadCompleted.removeValue(forKey: id) {
            readTimestamps[id] = completed.modifiedTime
        }
    }

    mutating func markAllRead(for account: AntigravityLoginIdentity? = nil) {
        for (id, completed) in unreadCompleted {
            if account == nil || completed.owner == account {
                readTimestamps[id] = completed.modifiedTime
                unreadCompleted.removeValue(forKey: id)
            }
        }
    }

    private static func readRows(in root: URL) throws -> [SummaryRow] {
        let url = root.appendingPathComponent("conversation_summaries.db")
        guard FileManager.default.fileExists(atPath: url.path) else { throw ReadError.unsupported }
        var db: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil)
        defer { sqlite3_close(db) }
        guard status == SQLITE_OK, let db else { throw ReadError.unavailable }
        sqlite3_busy_timeout(db, 250)
        let sql = """
            SELECT conversation_id, substr(title, 1, 512), status, coalesce(not_fully_idle, 0), coalesce(last_modified_time, 0)
            FROM conversation_summaries
            WHERE coalesce(killed, 0) = 0 AND coalesce(nesting_depth, 0) = 0
              AND coalesce(parent_conversation_id, '') = ''
              AND coalesce(source, '') IN ('', 'CORTEX_TRAJECTORY_SOURCE_UNSPECIFIED', 'CORTEX_TRAJECTORY_SOURCE_ANTIGRAVITY')
              AND coalesce(app_data_dir, '') IN ('', 'antigravity')
            ORDER BY last_modified_time DESC, conversation_id
            """
        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(db, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        guard prepared == SQLITE_OK else { throw prepared == SQLITE_ERROR ? ReadError.unsupported : ReadError.unavailable }
        var result: [SummaryRow] = []
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW {
            if let rawID = sqlite3_column_text(statement, 0), let id = UUID(uuidString: String(cString: rawID)),
               let rawStatus = sqlite3_column_text(statement, 2) {
                let title = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? ""
                let notFullyIdle = sqlite3_column_int64(statement, 3)
                let modifiedTime = sqlite3_column_int64(statement, 4)
                result.append(SummaryRow(
                    id: id,
                    title: title,
                    status: String(cString: rawStatus),
                    notFullyIdle: notFullyIdle,
                    modifiedTime: modifiedTime
                ))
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
        return holders.prefix(Int(bytes) / MemoryLayout<pid_t>.stride).contains { pid in
            AntigravityDesktopAccess.isLanguageServer(pid, in: bundle)
        }
    }
}

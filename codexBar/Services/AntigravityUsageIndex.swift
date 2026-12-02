import Foundation

nonisolated final class AntigravityUsageIndex: @unchecked Sendable {
    static let shared = AntigravityUsageIndex()
    private let lock = NSLock()

    private struct Count {
        let date: Date
        let tokens: Int
    }
    private struct Session {
        let url: URL
        let inode: UInt64
        var size: UInt64 = 0
        var offset: UInt64 = 0
        var modified = Date.distantPast
        var steps: [Int: Count] = [:]
    }
    private var sessions: [String: Session] = [:]

    static var desktopRoot: URL {
        let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { URL(fileURLWithPath: String(cString: $0)) }
        return (home ?? FileManager.default.homeDirectoryForCurrentUser).appendingPathComponent(".gemini/antigravity/brain")
    }

    func snapshot(root: URL = desktopRoot, statSince: Date, dailySince: Date, now: Date = Date(),
                  calendar: Calendar = .current) -> CodexStatsDB.Snapshot? {
        lock.lock()
        defer { lock.unlock() }
        let manager = FileManager.default
        let lower = min(statSince, calendar.startOfDay(for: dailySince))
        do {
            let directories = try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                               options: [.skipsHiddenFiles])
            var found = Set<String>()
            for directory in directories {
                guard try directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { continue }
                let logs = directory.appendingPathComponent(".system_generated/logs")
                let short = logs.appendingPathComponent("transcript.jsonl")
                let url = manager.fileExists(atPath: short.path) ? short : logs.appendingPathComponent("transcript_full.jsonl")
                guard manager.fileExists(atPath: url.path) else { continue }
                let attributes = try manager.attributesOfItem(atPath: url.path)
                guard let modified = attributes[.modificationDate] as? Date, modified >= lower,
                      let inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value,
                      let size = (attributes[.size] as? NSNumber)?.uint64Value else { continue }
                let id = directory.lastPathComponent
                found.insert(id)
                var session = sessions[id] ?? Session(url: url, inode: inode)
                if session.url != url || session.inode != inode || size < session.size || (size == session.size && session.modified != modified) {
                    session = Session(url: url, inode: inode)
                }
                if size != session.size || modified != session.modified {
                    try read(url: url, size: size, into: &session)
                    session.size = size
                    session.modified = modified
                    sessions[id] = session
                }
            }
            sessions = sessions.filter { found.contains($0.key) }
        } catch { return nil }

        guard sessions.values.contains(where: { !$0.steps.isEmpty }) else { return nil }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        format.dateFormat = "yyyy-MM-dd"
        var totals: [String: Int] = [:]
        var threads: [String: Set<String>] = [:]
        var active = Set<String>()
        var current = 0
        for (id, session) in sessions {
            for count in session.steps.values where count.date >= lower && count.date <= now {
                let day = format.string(from: count.date)
                let next = totals[day, default: 0].addingReportingOverflow(count.tokens)
                guard !next.overflow else { return nil }
                totals[day] = next.partialValue
                threads[day, default: []].insert(id)
                if count.date >= statSince {
                    let next = current.addingReportingOverflow(count.tokens)
                    guard !next.overflow else { return nil }
                    current = next.partialValue
                    active.insert(id)
                }
            }
        }
        return CodexStatsDB.Snapshot(stat: .init(threadCount: active.count, totalTokens: current),
                                     dailyTokens: totals, dailyThreads: threads)
    }

    private func read(url: URL, size: UInt64, into session: inout Session) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: session.offset)
        var unread = size - session.offset
        var pending = Data()
        while unread > 0 {
            guard let chunk = try handle.read(upToCount: Int(min(unread, 128 * 1024))), !chunk.isEmpty else {
                throw CocoaError(.fileReadUnknown)
            }
            unread -= UInt64(chunk.count)
            pending.append(chunk)
            var start = pending.startIndex
            while let end = pending[start...].firstIndex(of: 10) {
                if let event = AntigravityUsageEvent.decode(pending.subdata(in: start..<end)),
                   event.status == nil || event.status == "DONE", let date = event.date, let tokens = event.total {
                    session.steps[event.stepIndex] = Count(date: date, tokens: tokens)
                }
                start = pending.index(after: end)
            }
            let consumed = pending.distance(from: pending.startIndex, to: start)
            session.offset += UInt64(consumed)
            pending.removeFirst(consumed)
        }
    }
}

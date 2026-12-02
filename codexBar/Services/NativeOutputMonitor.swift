import Foundation

actor NativeOutputMonitor {
    private let platform: UsagePlatform
    private let root: URL
    private var lastDiscovery = Date.distantPast
    private var candidates: [URL] = []
    private struct ObservedFile {
        let size: Int
        let modified: Date
        let inode: UInt64
        let sample: NativeOutputSample?
    }
    private var files: [URL: ObservedFile] = [:]
    private var meter = TokenOutputMeter()

    init(platform: UsagePlatform, root: URL? = nil) {
        self.platform = platform
        if let root { self.root = root }
        else if platform == .antigravity { self.root = AntigravityUsageIndex.desktopRoot }
        else {
            let home = getpwuid(getuid()).flatMap { $0.pointee.pw_dir }.map { URL(fileURLWithPath: String(cString: $0)) }
            self.root = (home ?? FileManager.default.homeDirectoryForCurrentUser).appendingPathComponent(".codex/sessions")
        }
    }

    func read(at now: Date = Date()) -> TokenOutputSpeed {
        let manager = FileManager.default
        guard manager.isReadableFile(atPath: root.path) else { return .unavailable }
        do {
            if now.timeIntervalSince(lastDiscovery) >= 5 {
                candidates = try discover(since: now.addingTimeInterval(-120))
                let current = Set(candidates)
                files = files.filter { current.contains($0.key) }
                lastDiscovery = now
            }
            for url in candidates {
                guard let attrs = try? manager.attributesOfItem(atPath: url.path),
                      let modified = attrs[.modificationDate] as? Date, let size = (attrs[.size] as? NSNumber)?.intValue,
                      let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value else { continue }
                let prior = files[url]
                if prior?.size == size, prior?.modified == modified, prior?.inode == inode { continue }
                let sample = try latest(in: url, size: size)
                files[url] = ObservedFile(size: size, modified: modified, inode: inode, sample: sample)
                guard let sample, sample != prior?.sample else { continue }
                switch sample.phase {
                case .generating:
                    guard now.timeIntervalSince(modified) <= 10 else { continue }
                case .started, .completed:
                    guard (-2...120).contains(now.timeIntervalSince(sample.timestamp)) else { continue }
                }
                meter.observe(session: url.path, sample: sample, at: now)
            }
            return meter.status(at: now, sourceAvailable: true)
        } catch { return .unavailable }
    }

    private func discover(since cutoff: Date) throws -> [URL] {
        let manager = FileManager.default
        func recent(_ url: URL) -> Bool {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { $0 >= cutoff } ?? false
        }
        if platform == .antigravity {
            return try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]).compactMap { session in
                let logs = session.appendingPathComponent(".system_generated/logs")
                let short = logs.appendingPathComponent("transcript.jsonl")
                let source = manager.fileExists(atPath: short.path) ? short : logs.appendingPathComponent("transcript_full.jsonl")
                return recent(source) ? source : nil
            }
        }
        guard let walker = manager.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey],
                                              options: [.skipsHiddenFiles]) else { throw CocoaError(.fileReadUnknown) }
        var selected: [URL] = []
        for case let file as URL in walker where file.pathExtension == "jsonl" && recent(file) { selected.append(file) }
        return selected
    }

    private func latest(in url: URL, size: Int) throws -> NativeOutputSample? {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let start = max(0, size - 1024 * 1024)
        try handle.seek(toOffset: UInt64(start))
        guard let bytes = try handle.read(upToCount: size - start), let lastNewline = bytes.lastIndex(of: 10) else { return nil }
        let first: Data.Index
        if start == 0 { first = bytes.startIndex }
        else if let newline = bytes.firstIndex(of: 10) { first = bytes.index(after: newline) }
        else { return nil }
        guard first <= lastNewline else { return nil }
        var parser = CodexOutputSampleReader()
        var last: NativeOutputSample?
        for row in bytes[first..<lastNewline].split(separator: 10) {
            let value: NativeOutputSample?
            switch platform {
            case .codex:
                guard row.range(of: Data("event_msg".utf8)) != nil || row.range(of: Data("_call".utf8)) != nil
                        || row.range(of: Data("assistant".utf8)) != nil else { continue }
                value = parser.consume(Data(row))
            case .antigravity: value = NativeOutputSample.antigravity(Data(row))
            }
            if let value { last = value }
        }
        return last
    }
}

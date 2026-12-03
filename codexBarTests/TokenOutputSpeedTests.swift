import Foundation
import Testing
@testable import codexAppBar

struct TokenOutputSpeedTests {
    let start = Date(timeIntervalSince1970: 100)
    @Test func readsTwoRevisionsOfTheSameGeneratingDesktopStep() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appendingPathComponent("session/.system_generated/logs")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("transcript.jsonl")
        let now = Date()
        func line(_ count: Int) -> Data {
            let json = #"{"step_index":1,"type":"PLANNER_RESPONSE","status":"RUNNING","created_at":"\#(now.ISO8601Format())","output_tokens":\#(count)}"#
            return Data((json + "\n").utf8)
        }
        try line(10).write(to: file)
        let monitor = NativeOutputMonitor(platform: .antigravity, root: root)
        #expect(await monitor.read(at: now) == .waiting)
        try (line(10) + line(52)).write(to: file)
        #expect(await monitor.read(at: now.addingTimeInterval(1)) == .live(42, sessions: 1))
        #expect(TokenOutputSpeedLabel.label(.last(42), chinese: true) == "上次均速 42 tok/s")
        #expect(TokenOutputSpeedLabel.label(.unavailable, chinese: false) == "Speed unavailable")
    }
    @Test func combinesOnlyTheCommonIntervalAndResetsOnRollback() {
        var meter = TokenOutputMeter()
        func add(_ id: String, _ seconds: Double, _ count: Int) {
            let date = start.addingTimeInterval(seconds)
            meter.observe(session: id, sample: .init(request: id, timestamp: start, phase: .generating(count)), at: date)
        }
        add("one", 0, 100)
        #expect(meter.status(at: start, sourceAvailable: true) == .waiting)
        add("two", 1, 30)
        add("two", 2, 40)
        add("one", 2, 140)
        #expect(meter.status(at: start.addingTimeInterval(2), sourceAvailable: true) == .live(30, sessions: 2))
        add("one", 3, 4)
        #expect(meter.status(at: start.addingTimeInterval(3), sourceAvailable: true) == .waiting)
    }

    @Test func neverPromotesCompletedAveragesToLiveData() {
        var meter = TokenOutputMeter()
        meter.observe(session: "a", sample: .init(request: "one", timestamp: start, phase: .completed(tokens: 80, seconds: 2)), at: start)
        #expect(meter.status(at: start, sourceAvailable: true) == .last(40))
        #expect(meter.status(at: start.addingTimeInterval(61), sourceAvailable: true) == .idle)
        let newer = start.addingTimeInterval(1)
        meter.observe(session: "a", sample: .init(request: "two", timestamp: newer, phase: .completed(tokens: nil, seconds: nil)), at: newer)
        #expect(meter.status(at: newer, sourceAvailable: true) == .idle)
        #expect(meter.status(at: start, sourceAvailable: false) == .unavailable)
    }
}

import Foundation
import Testing
@testable import codexAppBar

struct TokenOutputSpeedTests {
    let start = Date(timeIntervalSince1970: 100)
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
        #expect(meter.status(at: start, sourceAvailable: false) == .unavailable)
    }
}

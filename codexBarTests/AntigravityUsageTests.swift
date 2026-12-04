import AppKit
import Foundation
import SwiftUI
import Testing
@testable import codexAppBar

struct AntigravityUsageTests {
    static func line(step: Int = 1, at time: String = "2026-12-02T02:00:00Z", fields: String) -> Data {
        Data(#"{"type":"PLANNER_RESPONSE","step_index":\#(step),"status":"DONE","created_at":"\#(time)",\#(fields)}"#.utf8)
    }

    @Test func countsEachNativeTokenCategoryOnce() throws {
        let line = Self.line(fields: #""input_tokens":20,"output_tokens":8,"cache_read_tokens":12,"cache_write_tokens":2,"reasoning_tokens":3"#)
        let event = try #require(AntigravityUsageEvent.decode(line))
        #expect(event.total == 42)
        #expect(event.outputTokens == 8)
        #expect(event.date != nil)
    }

    @Test func treatsUnknownIndependentlyFromMeasuredZero() {
        #expect(AntigravityUsageEvent.decode(Self.line(fields: #""model_id":"sample""#))?.total == nil)
        #expect(AntigravityUsageEvent.decode(Self.line(fields: #""output_tokens":0"#))?.total == 0)
        #expect(AntigravityUsageEvent.decode(Self.line(fields: #""output_tokens":-1"#))?.total == nil)
    }

    @MainActor @Test func bothNativeCardsUseTheirOwnPlatformAndFitOneColumn() {
        for platform in UsagePlatform.allCases {
            let service = TokenStatsService(platform: platform)
            service.stat = .init(threadCount: 2, totalTokens: 42)
            let view = TokenStatsView(service: service).environmentObject(LanguageSettings.shared)
                .environment(\.popupLiveUpdates, false).frame(width: PopupLayout.columnWidth, height: 250)
            let host = NSHostingView(rootView: view)
            let nativeWidth = host.fittingSize.width
            #expect(abs(nativeWidth - PopupLayout.columnWidth) <= 0.5)
            #expect(host.fittingSize.height == 250)
        }
        #expect(TokenStatsService.shared !== TokenStatsService.antigravity)
    }

    @Test func readsEachDesktopRequestOnceAcrossDaysAndPartialWrites() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let today = try Date("2026-12-01T16:00:00Z", strategy: .iso8601)
        let logs = root.appendingPathComponent("session/.system_generated/logs")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        let file = logs.appendingPathComponent("transcript.jsonl")
        let previous = Self.line(at: "2026-12-01T15:59:00Z", fields: #""output_tokens":9"#) + Data([10])
        let next = Self.line(step: 2, at: "2026-12-01T16:00:01Z", fields: #""input_tokens":11,"output_tokens":4"#)
        try (previous + previous + next).write(to: file)
        try (previous + next + Data([10])).write(to: logs.appendingPathComponent("transcript_full.jsonl"))
        let reader = AntigravityUsageIndex()
        func read() throws -> CodexStatsDB.Snapshot {
            try #require(reader.snapshot(root: root, statSince: today, dailySince: today.addingTimeInterval(-86400), now: today.addingTimeInterval(60), calendar: calendar))
        }
        #expect(try read().stat.totalTokens == 0)
        let append = try FileHandle(forWritingTo: file)
        try append.seekToEnd()
        try append.write(contentsOf: Data([10]))
        try append.close()
        #expect(try read().dailyTokens == ["2026-12-01": 9, "2026-12-02": 15])
        #expect(try read().stat.threadCount == 1)
    }

    @Test func persistsIncrementalCacheAcrossColdStarts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Shanghai"))
        let today = try Date("2026-12-01T16:00:00Z", strategy: .iso8601)
        let cacheURL = root.appendingPathComponent("cache/antigravity-usage-v1.json")
        let logs = root.appendingPathComponent("brain/session/.system_generated/logs")
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        let file = logs.appendingPathComponent("transcript.jsonl")
        let step1 = Self.line(step: 1, at: "2026-12-01T17:00:00Z", fields: #""input_tokens":10,"output_tokens":5"#) + Data([10])
        try step1.write(to: file)

        let firstReader = AntigravityUsageIndex(cacheURL: cacheURL)
        let firstSnapshot = try #require(firstReader.snapshot(
            root: root.appendingPathComponent("brain"),
            statSince: today,
            dailySince: today.addingTimeInterval(-86400),
            now: today.addingTimeInterval(7200),
            calendar: calendar
        ))
        #expect(firstSnapshot.stat.totalTokens == 15)
        #expect(FileManager.default.fileExists(atPath: cacheURL.path))

        let step2 = Self.line(step: 2, at: "2026-12-01T17:05:00Z", fields: #""input_tokens":20,"output_tokens":5"#) + Data([10])
        let append = try FileHandle(forWritingTo: file)
        try append.seekToEnd()
        try append.write(contentsOf: step2)
        try append.close()

        let coldStartReader = AntigravityUsageIndex(cacheURL: cacheURL)
        let reloaded = try #require(coldStartReader.snapshot(
            root: root.appendingPathComponent("brain"),
            statSince: today,
            dailySince: today.addingTimeInterval(-86400),
            now: today.addingTimeInterval(7200),
            calendar: calendar
        ))
        #expect(reloaded.stat.totalTokens == 40)
        #expect(reloaded.dailyTokens == ["2026-12-02": 40])
    }
}

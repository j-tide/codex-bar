import Darwin
import Foundation
import Testing
@testable import codexAppBar

struct AntigravityNativeQuotaTests {
    @Test func statusLineQueryWaitsForTheChildToExitBeforeReturning() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let program = folder.appendingPathComponent("agy-fixture")
        try """
        #!/bin/sh
        trap '' HUP TERM
        printf '{"email":"cli@example.test","plan_tier":"Pro","quota":{"gemini-5h":{"remaining_fraction":0.7}},"pid":%s}' "$$" > status-line.json
        exec /bin/sleep 30
        """.write(to: program, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: program.path)

        let data = try await OfficialUsageCommand.run(program: program, statusLineExecutable: program)
        struct Sample: Decodable { let pid: pid_t }
        let sample = try JSONDecoder().decode(Sample.self, from: data)
        let exited = kill(sample.pid, 0) == -1 && errno == ESRCH
        #expect(exited)
        #expect(try AntigravityNativeQuota.statusLine(data, sampled: .now).quota.hasReadings)
    }

    @Test func aSignedInStatusLineCanIdentifyTheAccountBeforeQuotasArrive() throws {
        let sample = Data(#"{"email":" User@Example.test ","agent_state":"idle"}"#.utf8)
        let projected = try AntigravityNativeQuota.projectStatusLine(sample)
        let status = try AntigravityNativeQuota.statusLine(projected, sampled: .now)
        #expect(status.email == "user@example.test" && !status.quota.hasReadings)
        let welcome = Data(#"{"email":"actual@example.test","agent_state":"initializing","quota":{"gemini-5h":{"remaining_fraction":0.9}}}"#.utf8)
        #expect(try AntigravityNativeQuota.statusLine(AntigravityNativeQuota.projectStatusLine(welcome), sampled: .now).email == "actual@example.test")
        for phase in ["authenticating", "initializing"] {
            let transient = Data(#"{"email":"old@example.test","agent_state":"\#(phase)"}"#.utf8)
            #expect(throws: AntigravityQuotaReadError.unavailable) { try AntigravityNativeQuota.projectStatusLine(transient) }
        }
    }
    let now = Date(timeIntervalSince1970: 1_796_170_800)
    @Test func decodesOfficialStatusLineWithAccountAndIndependentBuckets() throws {
        let input = Data(#"{"email":"Work@Example.test","plan_tier":"Pro","quota":{"gemini-weekly":{"remaining_fraction":0.9378,"reset_time":"2026-12-06T07:50:32Z"},"gemini-5h":{"remaining_fraction":0,"reset_in_seconds":3600},"3p-weekly":{"remaining_amount":230},"other-weekly":{"disabled":true,"remaining_fraction":0.1}}}"#.utf8)
        let result = try AntigravityNativeQuota.statusLine(input, sampled: now)
        #expect(result.email == "work@example.test")
        #expect(result.quota.plan == .pro)
        let groups = try #require(result.quota.groups)
        #expect(groups.map(\.id) == ["gemini","3p"])
        #expect(groups[0].buckets[0].remaining == 0)
        #expect(groups[0].buckets[0].resetDate == now.addingTimeInterval(3600))
        #expect(groups[0].buckets[1].remaining == 93.78)
        #expect(groups[1].buckets[0].remaining == nil)
        #expect(throws: AntigravityQuotaReadError.mismatchedAccount) {
            try AntigravityNativeQuota.statusLine(input, sampled: now, expected: "different@example.test")
        }
    }

    @Test func readsTheOfficialUsagePanelAndChecksTheAccount() throws {
        let text = "Models & Quota\nAccount: work@example.test\nGEMINI MODELS\nModels within this group: Gemini Flash, Gemini Pro\nWeekly Limit Remaining\n[====] 81.00%\nResets in 2 days 3 hours\nFive Hour Limit Remaining\n[==] 0.00%\nCLAUDE AND GPT MODELS\nWeekly Limit Remaining 18.00%"
        let report = try AntigravityNativeQuota.display([text], sampled: now)
        #expect(report.quota.plan == nil)
        #expect(try AntigravityNativeQuota.display([text, "当前套餐：Google AI Ultra (5×)"], sampled: now).quota.plan == .ultra5x)
        #expect(try AntigravityNativeQuota.display([text, "Plan: PRO", "Plan: ULTRA 20x"], sampled: now).quota.plan == nil)
        let groups = try #require(report.quota.groups)
        #expect(groups[0].buckets.map(\.remaining) == [81,0])
        #expect(groups[0].buckets[0].resetDate == now.addingTimeInterval(183600))
        #expect(groups[1].buckets[0].remaining == 18)
        #expect(throws: AntigravityQuotaReadError.mismatchedAccount) {
            try AntigravityNativeQuota.display([text], sampled: now, verifiedDesktopAccount: "other@example.test")
        }
        #expect(throws: AntigravityQuotaReadError.unavailable) { try AntigravityNativeQuota.display(["Models 15%"], sampled: now) }
    }

    @Test func readsDesktopPercentagesAfterInlineResetDescriptions() throws {
        let labels = [
            "Gemini Models", "Gemini Models",
            "Weekly Limit Remaining",
            "You have used some of your weekly limit, it will fully refresh in 2 days, 15 hours.",
            "28%",
            "Five Hour Limit Remaining",
            "You have used some of your 5-hour limit, it will fully refresh in 4 hours, 39 minutes.",
            "46%",
            "Claude and GPT models",
            "Weekly Limit Remaining", "100%",
            "Five Hour Limit Remaining", "100%",
        ]
        let report = try AntigravityNativeQuota.display(labels, sampled: now, verifiedDesktopAccount: "work@example.test")
        let groups = try #require(report.quota.groups)
        #expect(groups.map(\.id) == ["gemini", "3p"])
        #expect(groups[0].displayBuckets.map { $0.remaining.map { Int($0.rounded()) } } == [46, 28])
        #expect(groups[0].displayBuckets.map(\.resetDate) == [
            now.addingTimeInterval(4 * 3600 + 39 * 60),
            now.addingTimeInterval(2 * 86400 + 15 * 3600),
        ])
        #expect(groups[1].buckets.map(\.remaining) == [100, 100])
        #expect(groups[1].buckets.allSatisfy { $0.resetDate == nil })
    }

    @Test func parsesTabSeparatedUsageOutputWhenDesktopAccountIsVerified() throws {
        let tsv = """
        Gemini Models\tWeekly Limit Remaining\t34%\t2026-12-08T06:05:17Z
        Gemini Models\tFive Hour Limit Remaining\t55%\t2026-12-05T12:26:01Z
        Claude and GPT models\tWeekly Limit Remaining\t100%\t1970-01-01T00:00:00Z
        Claude and GPT models\tFive Hour Limit Remaining\t100%\t1970-01-01T00:00:00Z
        """
        #expect(throws: AntigravityQuotaReadError.unavailable) {
            try AntigravityNativeQuota.display([tsv], sampled: now)
        }
        let report = try AntigravityNativeQuota.display([tsv], sampled: now, verifiedDesktopAccount: "Work@Example.test")
        #expect(report.email == "work@example.test")
        let groups = try #require(report.quota.groups)
        #expect(groups.map(\.id) == ["gemini", "3p"])
        let geminiRemaining = groups[0].buckets.compactMap(\.remaining)
        #expect(geminiRemaining.count == 2)
        #expect(abs(geminiRemaining[0] - 34) < 0.0001)
        #expect(abs(geminiRemaining[1] - 55) < 0.0001)
        #expect(groups[0].buckets[0].resetDate == (try Date("2026-12-08T06:05:17Z", strategy: .iso8601)))
        #expect(groups[0].buckets[1].resetDate == (try Date("2026-12-05T12:26:01Z", strategy: .iso8601)))
        #expect(groups[1].buckets.map(\.remaining) == [100, 100])
        #expect(groups[1].buckets.allSatisfy { $0.resetDate == nil })
    }
}

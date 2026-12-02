import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct PlatformQuotaSummaryTests {
    let now = Date(timeIntervalSince1970: 1796176800)
    func build(_ pinned: String, _ mode: QuotaAmountMode, offline: Bool = false, desktopKnown: Bool = true) throws -> PlatformQuotaSummary {
        var codex = TokenAccount(email: "work@example.test", accountId: "one", chatgptAccountId: "work", planType: "plus")
        codex.weeklyUsedPercent = 26
        codex.fiveHourUsedPercent = 62
        codex.lastChecked = now
        let raw = #"{"last_updated":1796176800,"quota_groups":[{"display_name":"Gemini","buckets":[{"bucket_id":"gemini-5h","window":"5h","remaining_fraction":0.62},{"bucket_id":"gemini-weekly","window":"weekly","remaining_fraction":0.81}]},{"display_name":"Claude/GPT","buckets":[{"bucket_id":"3p-weekly","window":"weekly","remaining_fraction":0}]}]}"#
        let id = try #require(AntigravityLoginIdentity("g@example.test"))
        let desk = AntigravityAccount(identity: id, lastSeen: now, quota: try JSONDecoder().decode(AntigravityQuota.self, from: Data(raw.utf8)))
        return PlatformQuotaSummary.make(platforms: [.codex,.antigravity], codex: codex, desktop: desktopKnown ? desk : nil,
            pinnedGroup: pinned, amount: mode, sourceUnavailable: offline, desktopChecked: now, now: now)
    }

    @Test func pinnedGroupAndDirectionKeepTheLimitingWindow() throws {
        #expect(try build("gemini", .remaining).lines.map(\.text) == ["C 5h 38%","A G·5h 62%"])
        #expect(try build("gemini", .used).lines.map(\.text) == ["C 5h 62%","A G·5h 38%"])
        #expect(try build("3p", .remaining).lines.last?.value == "0%")
        #expect(try build("3p", .used).lines.last?.value == "100%")
    }

    @Test func missingGroupUnknownIdentityAndStaleReadingsStayDistinct() throws {
        #expect(try build("removed", .remaining).lines.last?.value == "—")
        #expect(try build("gemini", .remaining, desktopKnown: false).lines.last?.value == "—")
        #expect(try build("gemini", .remaining, offline: true).lines.last?.value == "62%*")
    }
}

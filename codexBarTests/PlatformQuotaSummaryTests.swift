import Foundation
import Testing
@testable import codexAppBar

@MainActor
struct PlatformQuotaSummaryTests {
    let now = Date(timeIntervalSince1970: 1796176800)
    func build(_ pinned: String, _ mode: QuotaAmountMode, platform: UsagePlatform = .antigravity,
               offline: Bool = false, codexKnown: Bool = true, desktopKnown: Bool = true) throws -> PlatformQuotaSummary {
        var codex = TokenAccount(email: "work@example.test", accountId: "one", chatgptAccountId: "work", planType: "plus")
        codex.weeklyUsedPercent = 26
        codex.fiveHourUsedPercent = 62
        codex.lastChecked = now
        let raw = #"{"last_updated":1796176800,"quota_groups":[{"display_name":"Gemini","buckets":[{"bucket_id":"gemini-5h","window":"5h","remaining_fraction":0.62},{"bucket_id":"gemini-weekly","window":"weekly","remaining_fraction":0.81}]},{"display_name":"Claude/GPT","buckets":[{"bucket_id":"3p-weekly","window":"weekly","remaining_fraction":0}]}]}"#
        let id = try #require(AntigravityLoginIdentity("g@example.test"))
        let desk = AntigravityAccount(identity: id, lastSeen: now, quota: try JSONDecoder().decode(AntigravityQuota.self, from: Data(raw.utf8)))
        return PlatformQuotaSummary.make(platform: platform, codex: codexKnown ? codex : nil, desktop: desktopKnown ? desk : nil,
            pinnedGroup: pinned, amount: mode, sourceUnavailable: offline, desktopChecked: now, now: now)
    }

    @Test func barsAndTooltipFollowOnlyTheSelectedPlatform() throws {
        let codex = try build("gemini", .remaining, platform: .codex)
        #expect(codex.lines.map(\.text) == ["5h 38%", "7d 74%"])
        #expect(codex.details.contains("work@example.test") && !codex.details.contains("g@example.test"))
        let antigravity = try build("gemini", .remaining)
        #expect(antigravity.lines.map(\.text) == ["5h 62%", "7d 81%"])
        #expect(antigravity.details.contains("g@example.test") && !antigravity.details.contains("work@example.test"))
        #expect(try build("gemini", .used).lines.map(\.text) == ["5h 38%", "7d 19%"])
        #expect(try build("3p", .remaining).lines.last?.value == "0%")
        #expect(try build("3p", .used).lines.last?.value == "100%")
    }

    @Test func missingGroupUnknownIdentityAndStaleReadingsStayDistinct() throws {
        #expect(try build("removed", .remaining).lines.map(\.text) == ["G 5h 62%", "G 7d 81%"])
        #expect(try build("gemini", .remaining, desktopKnown: false).lines.map(\.text) == ["—"])
        #expect(try build("gemini", .remaining, platform: .codex, codexKnown: false).lines.map(\.text) == ["7d —"])
        #expect(try build("gemini", .remaining, offline: true).lines.map(\.value) == ["62%*", "81%*"])
    }

    @Test func pinnedGeminiWithoutReadingsKeepsTheCurrentAccountsQuotaTracks() throws {
        let id = try #require(AntigravityLoginIdentity("desktop@example.test"))
        let raw = Data(#"{"last_updated":1796176800,"quota_groups":[{"display_name":"Gemini","buckets":[{"bucket_id":"gemini-5h","window":"5h"}]},{"display_name":"Claude / GPT","buckets":[{"bucket_id":"3p-5h","window":"5h","remaining_fraction":1},{"bucket_id":"3p-weekly","window":"weekly","remaining_fraction":0}]}]}"#.utf8)
        var desktop = AntigravityAccount(identity: id, lastSeen: now,
                                        quota: try JSONDecoder().decode(AntigravityQuota.self, from: raw))
        let fallback = PlatformQuotaSummary.make(platform: .antigravity, codex: nil, desktop: desktop, pinnedGroup: "gemini",
                                                 amount: .remaining, sourceUnavailable: false, desktopChecked: now, now: now)
        #expect(fallback.lines.map(\.text) == ["3P 5h 100%", "3P 7d 0%"])
        #expect(fallback.details.contains("Claude / GPT"))
        desktop.quota = nil
        let empty = PlatformQuotaSummary.make(platform: .antigravity, codex: nil, desktop: desktop, pinnedGroup: "gemini",
                                              amount: .remaining, sourceUnavailable: false, desktopChecked: now, now: now)
        #expect(empty.lines.first?.label.isEmpty == false)
        #expect(empty.lines.map(\.value) == ["—"])
    }

    @Test func singleProviderBarsUseOnlyItsReportedWindowsAndNeverInventAFullQuota() throws {
        var codex = TokenAccount(email: "work@example.test", accountId: "one", chatgptAccountId: "work", planType: "pro")
        codex.fiveHourUsedPercent = 52
        func codexLines() -> [MenuQuotaLine] {
            PlatformQuotaSummary.make(platform: .codex, codex: codex, desktop: nil, pinnedGroup: "gemini",
                                      amount: .remaining, sourceUnavailable: false, desktopChecked: nil, now: now).lines
        }
        #expect(codexLines().map(\.text) == ["7d —"])
        #expect(codexLines().first?.displayPercent == nil)
        codex.lastChecked = now
        codex.weeklyUsedPercent = 25
        #expect(codexLines().map(\.text) == ["7d 75%"])
        codex.planType = "plus"
        #expect(codexLines().map(\.text) == ["5h 48%", "7d 75%"])

        let raw = Data(#"{"last_updated":1796176800,"quota_groups":[{"display_name":"Gemini","buckets":[{"bucket_id":"gemini-weekly","window":"weekly","remaining_fraction":0.998},{"bucket_id":"gemini-5h","window":"5h"}]}]}"#.utf8)
        let identity = try #require(AntigravityLoginIdentity("g@example.test"))
        let desktop = AntigravityAccount(identity: identity, lastSeen: now, quota: try JSONDecoder().decode(AntigravityQuota.self, from: raw))
        let single = PlatformQuotaSummary.make(platform: .antigravity, codex: nil, desktop: desktop, pinnedGroup: "gemini",
                                               amount: .remaining, sourceUnavailable: false, desktopChecked: now, now: now)
        #expect(single.lines.map(\.value) == ["—", ">99%"])
        #expect(single.lines.first?.displayPercent == nil)
        let used = PlatformQuotaSummary.make(platform: .antigravity, codex: codex, desktop: desktop, pinnedGroup: "gemini",
                                             amount: .used, sourceUnavailable: true, desktopChecked: now, now: now)
        #expect(used.lines.map(\.text) == ["5h —", "7d <1%*"])
        let amount = try #require(used.lines.last?.displayPercent)
        #expect(abs(amount - 0.2) < 0.001)
    }
}

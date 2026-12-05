import Foundation
import Testing
@testable import codexAppBar

struct AntigravityQuotaTests {
    @Test func availabilityUsesRemainingQuotaForBothNativeAndCachedReadings() throws {
        let now = Date(timeIntervalSince1970: 1_796_176_800)
        func reading(_ groups: [[Double?]], forbidden: Bool = false, source: AntigravityQuota.Source? = nil) -> AntigravityQuota {
            let groups = groups.enumerated().map { index, values in
                AntigravityQuota.Group(displayName: "Group \(index)", buckets: values.enumerated().map { i, fraction in
                    .init(id: String(i), window: i == 0 ? "5h" : "weekly", remainingFraction: fraction, resetTime: nil)
                })
            }
            return .init(groups: groups, models: nil, lastUpdated: Int64(now.timeIntervalSince1970),
                         subscriptionTier: nil, isForbidden: forbidden, source: source)
        }
        for source: AntigravityQuota.Source? in [nil, .imported] {
            #expect(reading([], source: source).availability == .unread)
            #expect(reading([[nil, nil]], source: source).availability == .unread)
            #expect(reading([[nil, 0.6]], source: source).availability == .partial)
            #expect(reading([[0.6, 0.0]], source: source).availability == .unavailable)
            #expect(reading([[0.6, 0.0], [0.3]], source: source).availability == .available)
            #expect(reading([[0.7]], forbidden: true, source: source).availability == .unavailable)
        }
        let native = reading([[1.0]])
        #expect(!native.isCached(at: now.addingTimeInterval(599)))
        #expect(native.isCached(at: now.addingTimeInterval(600)))
        #expect(native.isCached(at: now.addingTimeInterval(-1)))
        #expect(reading([[1.0]], source: .imported).isCached(at: now))
        #expect(!reading([], source: .imported).isCached(at: now))
        let identity = try #require(AntigravityLoginIdentity("Example@domain.test"))
        let imported = AntigravityAccount(identity: identity, lastSeen: now, quota: nil)
        #expect(imported.displayName == "@example" && imported.email == "example@domain.test")
    }

    @MainActor @Test func summaryIncludesUsableCachedAccountsInTheTotal() {
        #expect(AccountAvailabilitySummary(states: [.available, .available, .available], cachedCount: 2).label ==
                (L.zh ? "全部可用 · 3" : "All available · 3"))
        #expect(AccountAvailabilitySummary(states: [.available, .unavailable], cachedCount: 2).label ==
                (L.zh ? "1 可用 · 1 不可用" : "1 available · 1 unavailable"))
        #expect(AccountAvailabilitySummary(states: [.unread]).label ==
                (L.zh ? "待读取 · 1" : "Unread · 1"))
        #expect(AccountAvailabilitySummary(states: [.unread, .unavailable, .partial]).label ==
                (L.zh ? "1 不可用 · 1 读数不全 · 1 待读取" : "1 unavailable · 1 partial · 1 unread"))
    }

    @Test func interpretsGroupedFractionsAndIndependentModelPercentages() throws {
        let source = Data(#"{"last_updated":1796176800,"quota_groups":[{"display_name":"Gemini","buckets":[{"bucket_id":"gemini-5h","window":"5h","remaining_fraction":0.62,"reset_time":"2026-12-03T06:00:00Z"},{"bucket_id":"gemini-weekly","window":"weekly","remaining_fraction":0}]}],"models":[{"name":"other","percentage":87}]}"#.utf8)
        let quota = try JSONDecoder().decode(AntigravityQuota.self, from: source)
        let group = try #require(quota.groups?.first)
        #expect(group.id == "gemini")
        #expect(group.buckets.map(\.remaining) == [62, 0])
        #expect(group.buckets.map(\.windowLabel) == ["5h","7d"])
        #expect(group.buckets.first?.resetDate != nil)
        guard case .groups(let displayed) = quota.displayRows else { Issue.record("Expected grouped quotas"); return }
        #expect(displayed == [group])
        #expect(quota.models?.first?.remaining == 87)
        #expect(quota.observedAt?.timeIntervalSince1970 == 1796176800)
    }

    @Test func overviewShowsEveryReportedGroupAndKeepsTheirWindowsTogether() throws {
        let native = Data(#"{"email":"account@example.test","quota":{"gemini-5h":{"remaining_fraction":0.5},"gemini-weekly":{"remaining_fraction":0},"3p-5h":{"remaining_fraction":1},"3p-weekly":{"remaining_fraction":0.25},"3p-extra-5h":{"remaining_fraction":0.75}}}"#.utf8)
        let quota = try AntigravityNativeQuota.statusLine(native, sampled: .now).quota
        guard case .groups(let groups) = quota.displayRows else { Issue.record("Expected grouped quotas"); return }
        #expect(groups.map(\.id) == ["gemini", "3p", "3p-extra"])
        #expect(groups.map(\.compactName) == ["Gemini", "Claude/GPT", "3p-extra"])
        #expect(groups.map { $0.displayBuckets.compactMap(\.remaining) } == [[50, 0], [100, 25], [75]])
        #expect(quota.displayRows.count == 3)
    }

    @Test func overviewShowsEveryIndividualModelWhenGroupReadingsAreMissing() throws {
        for buckets in ["[]", #"[{"bucket_id":"gemini-5h","window":"5h"}]"#] {
            let source = Data(#"{"last_updated":1796176800,"quota_groups":[{"display_name":"Gemini","buckets":\#(buckets)}],"models":[{"name":"Gemini","percentage":0},{"name":"Claude","percentage":48},{"name":"GPT","percentage":18}]}"#.utf8)
            let quota = try JSONDecoder().decode(AntigravityQuota.self, from: source)
            guard case .models(let models) = quota.displayRows else { Issue.record("Expected model readings"); return }
            #expect(models.map(\.name) == ["Gemini", "Claude", "GPT"])
            #expect(models.compactMap(\.remaining) == [0, 48, 18])
            #expect(quota.displayRows.count == 3)
            #expect(quota.availability == .available)
        }
    }

    @Test func missingAndInvalidQuantitiesRemainUnknown() throws {
        let data = Data(#"{"models":[{"name":"unknown","percentage":-1}]}"#.utf8)
        let value = try JSONDecoder().decode(AntigravityQuota.self, from: data)
        #expect(value.groups == nil)
        #expect(value.models?.first?.remaining == nil)
        let bucket = AntigravityQuota.Bucket(id: "sample", window: "5h", remainingFraction: 1.5, resetTime: nil)
        #expect(bucket.remaining == nil)
    }

    @Test func presentationKeepsFiveHoursBeforeWeeklyRegardlessOfSourceOrder() throws {
        let source = Data(#"{"quota_groups":[{"display_name":"Gemini","buckets":[{"bucket_id":"gemini-weekly","window":"weekly","remaining_fraction":0.25},{"bucket_id":"gemini-5h","window":"5h","remaining_fraction":0.5}]}]}"#.utf8)
        let quota = try JSONDecoder().decode(AntigravityQuota.self, from: source)
        let group = try #require(quota.groups?.first)
        #expect(group.displayBuckets.map(\.windowLabel) == ["5h", "7d"])
        #expect(group.displayBuckets.map(\.remaining) == [50, 25])
        let identity = try #require(AntigravityLoginIdentity("sample@example.test"))
        let account = AntigravityAccount(identity: identity, lastSeen: .now, quota: quota)
        let menu = PlatformQuotaSummary.make(platform: .antigravity, codex: nil, desktop: account,
                                              pinnedGroup: "gemini", amount: .remaining, sourceUnavailable: false, desktopChecked: nil)
        #expect(menu.lines.map(\.window) == ["5h", "7d"])
    }

    @Test func epochZeroResetTimeIsIgnoredAsNil() throws {
        let epoch = AntigravityQuota.Bucket(id: "3p-5h", window: "5h", remainingFraction: 1.0, resetTime: "1970-01-01T00:00:00Z")
        let ancient = AntigravityQuota.Bucket(id: "3p-7d", window: "weekly", remainingFraction: 1.0, resetTime: "1999-12-31T23:59:59Z")
        let real = AntigravityQuota.Bucket(id: "gemini-5h", window: "5h", remainingFraction: 0.85, resetTime: "2026-12-03T14:42:00Z")

        #expect(epoch.resetDate == nil)
        #expect(ancient.resetDate == nil)
        #expect(real.resetDate != nil)
    }

    @Test func formatResetDateFormatsSameDayAndCrossDayConcisely() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 10, minute: 0)))
        let sameDay = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 14, minute: 42)))
        let crossDay = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 6, minute: 20)))

        #expect(QuotaResetPresentation(resetAt: sameDay, now: now, zh: true, calendar: calendar).description == "14:42 重置")
        #expect(QuotaResetPresentation(resetAt: sameDay, now: now, zh: false, calendar: calendar).description == "Resets 14:42")
        #expect(QuotaResetPresentation(resetAt: crossDay, now: now, zh: true, calendar: calendar).description == "12/08 06:20 重置")
        #expect(QuotaResetPresentation(resetAt: crossDay, now: now, zh: false, calendar: calendar).description == "Resets 12/08 06:20")

        let passed = QuotaResetPresentation(resetAt: sameDay, now: sameDay.addingTimeInterval(60), zh: true, calendar: calendar)
        #expect(passed.countdown == nil)
        #expect(passed.description == "上次报告的配额重置时间 14:42 已过")
        let missing = QuotaResetPresentation(resetAt: nil, now: now, zh: false, calendar: calendar)
        #expect(missing.countdown == nil)
        #expect(missing.description == "No reset time reported")
    }

    @Test func groupedAndLegacyModelsShareResetTimestampParsing() throws {
        let raw = "2026-12-05T06:00:00.250Z"
        let bucket = AntigravityQuota.Bucket(id: "gemini-5h", window: "5h", remainingFraction: 0.4, resetTime: raw)
        let model = AntigravityQuota.Model(name: "Gemini", percentage: 40, resetTime: raw)
        let reset = try #require(bucket.resetDate)
        #expect(model.resetDate == reset)
        #expect(abs(reset.timeIntervalSince1970.rounded(.down) + 0.25 - reset.timeIntervalSince1970) < 0.001)
        #expect(AntigravityQuota.Model(name: "Gemini", percentage: 100, resetTime: "1970-01-01T00:00:00Z").resetDate == nil)
    }

    @Test(arguments: [(-60.0, nil), (0.0, nil), (25.0, "<1m"), (2_100.0, "35m"),
                      (15_120.0, "4h 12m"), (237_600.0, "2d 18h")])
    func resetCountdownUsesTwoCompactUnitsAndStopsAtReset(seconds: TimeInterval, expected: String?) {
        let now = Date(timeIntervalSince1970: 1_796_176_800)
        #expect(QuotaResetPresentation(resetAt: now.addingTimeInterval(seconds), now: now, zh: true).countdown == expected)
    }
}

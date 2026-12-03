import Foundation
import Testing
@testable import codexAppBar

struct AntigravityQuotaTests {
    @Test func cardAvailabilityDistinguishesMissingPartialAndCachedReadings() throws {
        let now = Date(timeIntervalSince1970: 1_796_176_800)
        func reading(_ groups: [[Double?]], forbidden: Bool = false) -> AntigravityQuota {
            let groups = groups.enumerated().map { index, values in
                AntigravityQuota.Group(displayName: "Group \(index)", buckets: values.enumerated().map { i, fraction in
                    .init(id: String(i), window: i == 0 ? "5h" : "weekly", remainingFraction: fraction, resetTime: nil)
                })
            }
            return .init(groups: groups, models: nil, lastUpdated: Int64(now.timeIntervalSince1970),
                         subscriptionTier: nil, isForbidden: forbidden)
        }
        #expect(reading([]).availability(at: now) == .unread)
        #expect(reading([[nil, nil]]).availability(at: now) == .unread)
        #expect(reading([[nil, 0.6]]).availability(at: now) == .partial)
        #expect(reading([[0.6, 0.0]]).availability(at: now) == .unavailable)
        #expect(reading([[0.6, 0.0], [0.3]]).availability(at: now) == .available)
        #expect(reading([[0.7]], forbidden: true).availability(at: now) == .unavailable)
        let native = reading([[1.0]])
        #expect(native.availability(at: now.addingTimeInterval(599)) == .available)
        #expect(native.availability(at: now.addingTimeInterval(600)) == .cached)
        #expect(native.availability(at: now.addingTimeInterval(-1)) == .cached)
        var archived = native
        archived.source = .imported
        #expect(archived.availability(at: now) == .cached)
        let identity = try #require(AntigravityLoginIdentity("Example@domain.test"))
        let imported = AntigravityAccount(identity: identity, lastSeen: now, quota: nil)
        #expect(imported.displayName == "@example" && imported.email == "example@domain.test")
    }

    @MainActor @Test func summaryCountsFreshCachedAndNeverReadAccountsSeparately() {
        #expect(AccountAvailabilitySummary(states: [.cached, .available, .cached]).label ==
                (L.zh ? "1 可用 · 2 缓存" : "1 available · 2 cached"))
        #expect(AccountAvailabilitySummary(states: [.cached, .cached]).label ==
                (L.zh ? "缓存 · 2" : "Cached · 2"))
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
            #expect(quota.availability(at: Date(timeIntervalSince1970: 1796176800)) == .available)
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
        let menu = PlatformQuotaSummary.make(platforms: [.antigravity], codex: nil, desktop: account,
                                              pinnedGroup: "gemini", amount: .remaining, sourceUnavailable: false, desktopChecked: nil)
        #expect(menu.lines.map(\.window) == ["G·5h", "G·7d"])
    }
}

import Foundation
import Testing
@testable import codexAppBar

struct AntigravityQuotaTests {
    @Test func cardAvailabilityDistinguishesUnknownFromExhaustedAndStale() throws {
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
        #expect(reading([]).isAvailable(at: now) == nil)
        #expect(reading([[nil, 0.6]]).isAvailable(at: now) == nil)
        #expect(reading([[0.6, 0.0]]).isAvailable(at: now) == false)
        #expect(reading([[0.6, 0.0], [0.3]]).isAvailable(at: now) == true)
        #expect(reading([[0.7]], forbidden: true).isAvailable(at: now) == false)
        #expect(reading([[1.0]]).isAvailable(at: now.addingTimeInterval(601)) == nil)
        let identity = try #require(AntigravityLoginIdentity("Example@domain.test"))
        let imported = AntigravityAccount(identity: identity, lastSeen: now, quota: nil)
        #expect(imported.displayName == "@example" && imported.email == "example@domain.test")
    }

    @Test func interpretsGroupedFractionsAndIndependentModelPercentages() throws {
        let source = Data(#"{"last_updated":1796176800,"quota_groups":[{"display_name":"Gemini","buckets":[{"bucket_id":"gemini-5h","window":"5h","remaining_fraction":0.62,"reset_time":"2026-12-03T06:00:00Z"},{"bucket_id":"gemini-weekly","window":"weekly","remaining_fraction":0}]}],"models":[{"name":"other","percentage":87}]}"#.utf8)
        let quota = try JSONDecoder().decode(AntigravityQuota.self, from: source)
        let group = try #require(quota.groups?.first)
        #expect(group.id == "gemini")
        #expect(group.buckets.map(\.remaining) == [62, 0])
        #expect(group.buckets.map(\.windowLabel) == ["5h","7d"])
        #expect(group.buckets.first?.resetDate != nil)
        #expect(quota.models?.first?.remaining == 87)
        #expect(quota.observedAt?.timeIntervalSince1970 == 1796176800)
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

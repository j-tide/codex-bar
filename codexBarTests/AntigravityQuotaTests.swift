import Foundation
import Testing
@testable import codexAppBar

struct AntigravityQuotaTests {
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
}

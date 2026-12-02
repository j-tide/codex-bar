import Foundation

nonisolated struct AntigravityQuota: Codable, Equatable, Sendable {
    struct Bucket: Codable, Identifiable, Equatable, Sendable {
        let id: String
        let window: String
        let remainingFraction: Double?
        let resetTime: String?
        enum CodingKeys: String, CodingKey {
            case id = "bucket_id", window, remainingFraction = "remaining_fraction", resetTime = "reset_time"
        }
        var remaining: Double? {
            guard let remainingFraction, (0...1).contains(remainingFraction) else { return nil }
            return remainingFraction * 100
        }
        var resetDate: Date? { resetTime.flatMap { try? Date($0, strategy: .iso8601) } }
        var windowLabel: String { window == "weekly" ? "7d" : window }
    }
    struct Group: Codable, Identifiable, Equatable, Sendable {
        let displayName: String
        let buckets: [Bucket]
        enum CodingKeys: String, CodingKey { case displayName = "display_name", buckets }
        var id: String {
            if buckets.contains(where: { $0.id.hasPrefix("gemini-") }) { return "gemini" }
            if buckets.contains(where: { $0.id.hasPrefix("3p-") }) { return "3p" }
            return displayName
        }
        var shortName: String {
            switch id { case "gemini": "G"; case "3p": "3P"; default: String(displayName.prefix(3)) }
        }
    }
    struct Model: Codable, Identifiable, Equatable, Sendable {
        let name: String
        let percentage: Double?
        let resetTime: String?
        enum CodingKeys: String, CodingKey { case name, percentage, resetTime = "reset_time" }
        var id: String { name }
        var remaining: Double? { percentage.flatMap { (0...100).contains($0) ? $0 : nil } }
    }
    let groups: [Group]?
    let models: [Model]?
    let lastUpdated: Int64?
    let subscriptionTier: String?
    let isForbidden: Bool?
    enum CodingKeys: String, CodingKey {
        case groups = "quota_groups", models, lastUpdated = "last_updated", subscriptionTier = "subscription_tier", isForbidden = "is_forbidden"
    }
    var observedAt: Date? {
        guard let lastUpdated, lastUpdated > 0 else { return nil }
        let time = Double(lastUpdated)
        return Date(timeIntervalSince1970: time >= 1_000_000_000_000 ? time / 1000 : time)
    }
}

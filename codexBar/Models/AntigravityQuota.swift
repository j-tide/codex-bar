import Foundation

nonisolated enum AccountQuotaAvailability: CaseIterable, Sendable {
    case available, unavailable, cached, partial, unread
}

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
        var windowLabel: String {
            switch window.lowercased() {
            case "5h", "fivehour": "5h"
            case "weekly", "7d": "7d"
            default: window
            }
        }
        fileprivate var displayOrder: Int {
            switch windowLabel { case "5h": 0; case "7d": 1; default: 2 }
        }
    }
    struct Group: Codable, Identifiable, Equatable, Sendable {
        let displayName: String
        let buckets: [Bucket]
        enum CodingKeys: String, CodingKey { case displayName = "display_name", buckets }
        var displayBuckets: [Bucket] { buckets.sorted { $0.displayOrder < $1.displayOrder } }
        var id: String {
            for bucket in buckets {
                guard let separator = bucket.id.lastIndex(of: "-") else { continue }
                let group = bucket.id[..<separator]
                if group == "gemini" || group == "3p" { return String(group) }
            }
            return displayName
        }
        var shortName: String {
            switch id { case "gemini": "G"; case "3p": "3P"; default: String(displayName.prefix(3)) }
        }
        var compactName: String {
            switch id { case "gemini": "Gemini"; case "3p": "Claude/GPT"; default: displayName }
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
    var rawTier: String? = nil
    enum Source: String, Codable, Sendable {
        case imported

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            switch try container.decode(String.self) {
            case "toolsCache", "imported": self = .imported
            default: throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown quota source")
            }
        }
    }
    var source: Source? = nil
    enum CodingKeys: String, CodingKey {
        case groups = "quota_groups", models, lastUpdated = "last_updated", subscriptionTier = "subscription_tier", isForbidden = "is_forbidden"
        case rawTier = "raw_tier", source
    }
    enum DisplayRows {
        case groups([Group]), models([Model]), empty

        var count: Int {
            switch self {
            case .groups(let groups): groups.count
            case .models(let models): models.count
            case .empty: 0
            }
        }
    }

    var displayRows: DisplayRows {
        let groups = (groups ?? []).filter { !$0.buckets.isEmpty }
        if !groups.isEmpty && (hasGroupReadings || !hasModelReadings) { return .groups(groups) }
        if let models, !models.isEmpty { return .models(models) }
        return .empty
    }
    var plan: AntigravityPlan? { AntigravityPlan.resolve(rawTier: rawTier, name: subscriptionTier) }
    private var hasGroupReadings: Bool { groups?.contains { $0.buckets.contains { $0.remaining != nil } } == true }
    private var hasModelReadings: Bool { models?.contains { $0.remaining != nil } == true }
    var hasReadings: Bool { isForbidden == true || hasGroupReadings || hasModelReadings }
    var observedAt: Date? {
        guard let lastUpdated, lastUpdated > 0 else { return nil }
        let time = Double(lastUpdated)
        return Date(timeIntervalSince1970: time >= 1_000_000_000_000 ? time / 1000 : time)
    }

    func isFresh(at date: Date) -> Bool {
        guard let observedAt else { return false }
        return (0..<600).contains(date.timeIntervalSince(observedAt))
    }

    /// One usable model group is enough. Each of its quota windows must still have capacity.
    func availability(at date: Date) -> AccountQuotaAvailability {
        guard hasReadings else { return .unread }
        guard source != .imported, isFresh(at: date) else { return .cached }
        if isForbidden == true { return .unavailable }
        let limits: [[Double?]]
        switch displayRows {
        case .groups(let groups):
            limits = groups.map { $0.buckets.map(\.remaining) }
        case .models(let models):
            limits = models.map { [$0.remaining] }
        case .empty:
            return .unread
        }
        if limits.contains(where: { !$0.isEmpty && $0.allSatisfy { ($0 ?? 0) > 0 } }) { return .available }
        if !limits.isEmpty && limits.allSatisfy({ $0.contains(0) }) { return .unavailable }
        return .partial
    }
}

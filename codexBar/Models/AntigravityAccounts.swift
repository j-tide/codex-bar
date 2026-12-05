import Foundation

nonisolated struct AntigravityAccount: Identifiable, Codable, Equatable, Sendable {
    let identity: AntigravityLoginIdentity
    var lastSeen: Date
    var quota: AntigravityQuota?
    struct PlanReading: Equatable, Codable, Sendable {
        let plan: AntigravityPlan
        let date: Date
        let source: AntigravityQuota.Source?

        func merging(_ next: Self) -> Self {
            let nextWins = next.date > date || (next.date == date && (next.source == nil || source != nil))
            let (latest, earlier) = nextWins ? (next, self) : (self, next)
            // A newer generic Ultra reading confirms the family, while only an explicit tier supplies its multiplier.
            if latest.plan == .ultra, earlier.plan == .ultra5x || earlier.plan == .ultra20x {
                return Self(plan: earlier.plan, date: latest.date, source: latest.source)
            }
            return latest
        }
    }
    var lastKnownPlan: PlanReading? = nil
    var subscriptionValidThrough: DateComponents? = nil
    var displayPlan: AntigravityPlan? { lastKnownPlan?.plan ?? quota?.plan }
    var id: String { identity.email }
    var email: String { identity.email }
    var displayName: String { "@" + email.prefix(while: { $0 != "@" }) }

    mutating func apply(_ incoming: AntigravityQuota) {
        guard let date = incoming.observedAt else { return }
        if lastKnownPlan == nil, let plan = quota?.plan, let previous = quota?.observedAt {
            lastKnownPlan = PlanReading(plan: plan, date: previous, source: quota?.source)
        }
        if let plan = incoming.plan {
            let reading = PlanReading(plan: plan, date: date, source: incoming.source)
            lastKnownPlan = lastKnownPlan?.merging(reading) ?? reading
        }
        guard incoming.hasReadings else { return }
        if let previous = quota?.observedAt {
            if date < previous || (date == previous && incoming.source == .imported && quota?.source == nil) { return }
        }
        quota = incoming
    }
}

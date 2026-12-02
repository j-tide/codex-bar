import Foundation

nonisolated struct AntigravityAccount: Identifiable, Codable, Equatable, Sendable {
    let identity: AntigravityLoginIdentity
    var lastSeen: Date
    var quota: AntigravityQuota?
    var id: String { identity.email }
    var email: String { identity.email }
}

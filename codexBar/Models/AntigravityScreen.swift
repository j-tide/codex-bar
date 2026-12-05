import Foundation

nonisolated struct AntigravityScreenItem: Sendable {
    let role: String
    let labels: [String]
    let actionable: Bool
    let selected: Bool
    var depth = 0
    var url: URL?
    func matches(_ options: [String]) -> Bool { labels.contains { AntigravityAccountLabels.matches($0, options) } }
}

nonisolated struct AntigravityScreen: Sendable {
    let items: [AntigravityScreenItem]
}

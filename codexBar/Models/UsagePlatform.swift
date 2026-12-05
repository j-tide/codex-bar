import Foundation

enum UsagePlatform: String, CaseIterable, Identifiable, Sendable {
    case codex, antigravity

    var id: Self { self }
    var name: String { self == .codex ? "Codex" : "Antigravity" }
}

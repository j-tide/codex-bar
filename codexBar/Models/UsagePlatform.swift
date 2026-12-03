import Foundation

enum UsagePlatform: String, CaseIterable, Identifiable, Sendable {
    case codex, antigravity
    static let selectionKey = "viewedUsagePlatform"

    static func selected(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: selectionKey).flatMap(Self.init(rawValue:)) ?? .codex
    }

    var id: Self { self }
    var name: String { self == .codex ? "Codex" : "Antigravity" }
}

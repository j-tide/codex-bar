import Foundation

enum PanelPreferences {
    static let appearanceKey = "popupAppearance"
    static let defaultAppearance = "system"
    static let pinnedGroupKey = "antigravity.pinnedGroup"
    static let defaultPinnedGroup = "gemini"

    static func appearance(in defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: appearanceKey) ?? defaultAppearance
    }

    static func pinnedGroup(in defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: pinnedGroupKey) ?? defaultPinnedGroup
    }
}

extension UsagePlatform {
    static let selectionKey = "viewedUsagePlatform"

    static func selected(in defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: selectionKey).flatMap(Self.init(rawValue:)) ?? .codex
    }
}

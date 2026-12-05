import Foundation
import XCTest
@testable import codexAppBar

final class PanelPreferencesTests: XCTestCase {
    func testExistingPanelKeysAndDefaults() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(PanelPreferences.appearance(in: defaults), "system")
        XCTAssertEqual(PanelPreferences.pinnedGroup(in: defaults), "gemini")
        XCTAssertEqual(L.languageKey, "languageOverride")
        defaults.set("dark", forKey: "popupAppearance")
        defaults.set("other", forKey: "antigravity.pinnedGroup")
        XCTAssertEqual(PanelPreferences.appearance(in: defaults), "dark")
        XCTAssertEqual(PanelPreferences.pinnedGroup(in: defaults), "other")
        XCTAssertEqual(RefreshFrequencyOption.allCases.map(\.interval), [10, 30, 60, 120])
    }
}

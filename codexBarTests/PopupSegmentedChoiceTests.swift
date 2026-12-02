import AppKit
import SwiftUI
import Testing
@testable import codexAppBar

@MainActor
struct PopupSegmentedChoiceTests {
    @Test func languageAndPlatformChoicesUseTheSameNativeControlHeight() {
        let language = PopupSegmentedChoice(choices: ["zh","en"], selection: .constant("zh"), minimumWidth: 32,
                                            text: { $0 == "zh" ? "中" : "EN" }, accessibleName: { $0 })
        let platforms = PopupSegmentedChoice(choices: UsagePlatform.allCases, selection: .constant(.antigravity), minimumWidth: 54,
                                             text: { $0.name }, accessibleName: { $0.name })
        let first = NSHostingView(rootView: language).fittingSize
        let second = NSHostingView(rootView: platforms).fittingSize
        #expect(first.height == second.height)
        #expect(first.height >= 26)
        #expect(second.width > first.width && second.width < 180)
    }
}

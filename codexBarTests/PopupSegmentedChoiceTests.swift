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
        let periods = PopupSegmentedChoice(choices: TokenStatsRange.allCases, selection: .constant(.today), minimumWidth: 44,
                                           segmentHeight: 24, text: { $0.rawValue }, accessibleName: { $0.rawValue })
        let first = NSHostingView(rootView: language).fittingSize
        let second = NSHostingView(rootView: platforms).fittingSize
        #expect(first.height == second.height)
        #expect(first.height >= 26)
        #expect(second.width > first.width && second.width < 180)
        #expect(NSHostingView(rootView: periods).fittingSize == NSSize(width: 138, height: 30))
    }
}

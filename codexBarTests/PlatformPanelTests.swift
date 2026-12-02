import AppKit
import Foundation
import SwiftUI
import Testing
@testable import codexAppBar

@MainActor
struct PlatformPanelTests {
    @Test func viewingPlatformsIsIndependentOfAuthorizedConnection() throws {
        let suite = "tests.platform.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AntigravityStore(library: .init(file: nil), desktop: TestAntigravityDesktop(.signedOut))
        for platform in UsagePlatform.allCases {
            defaults.set(platform.rawValue, forKey: "viewedUsagePlatform")
            #expect(UsagePlatform(rawValue: defaults.string(forKey: "viewedUsagePlatform") ?? "") == platform)
            #expect(!store.enabled && store.accounts.isEmpty)
        }
        let view = NSHostingView(rootView: AntigravityPanel(store: store)
            .environmentObject(LanguageSettings.shared)
            .frame(height: 190))
        #expect(abs(view.fittingSize.width - PopupLayout.columnWidth) <= 1)
    }
}

import AppKit
import Foundation
import SwiftUI
import Testing
@testable import codexAppBar

@MainActor
struct PlatformPanelTests {
    @Test func inspectingAnAccountDoesNotChangeManagerSelection() throws {
        let directory = try AntigravityAccountDirectory.decode(Data(#"{"accounts":[{"id":"work","email":"work@example.test"},{"id":"home","email":"home@example.test"}],"current_account_id":"work"}"#.utf8))
        #expect(AntigravityPanel.inspectedAccount(id: nil, in: directory)?.id == "work")
        #expect(AntigravityPanel.inspectedAccount(id: "home", in: directory)?.id == "home")
        #expect(AntigravityPanel.inspectedAccount(id: "removed", in: directory)?.id == "work")
        #expect(directory.managerAccountID == "work")
    }
    @Test func viewingPlatformsIsIndependentOfAuthorizedConnection() throws {
        let suite = "tests.platform.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AntigravityStore(defaults: defaults, cacheURL: nil)
        for platform in UsagePlatform.allCases {
            defaults.set(platform.rawValue, forKey: "viewedUsagePlatform")
            #expect(UsagePlatform(rawValue: defaults.string(forKey: "viewedUsagePlatform") ?? "") == platform)
            #expect(!store.enabled && store.directory == nil)
        }
        let view = NSHostingView(rootView: AntigravityPanel(store: store).frame(width: PopupLayout.width, height: 245))
        #expect(view.fittingSize.width == PopupLayout.width)
    }
}

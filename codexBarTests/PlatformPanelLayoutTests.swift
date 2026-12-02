import AppKit
import Foundation
import SwiftUI
import Testing
@testable import codexAppBar

@MainActor
struct PlatformPanelLayoutTests {
    @Test func bothPlatformPagesStayWithinTheNativePanel() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let suite = "tests.panel.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let fixture = Data(#"""
        {"accounts":[{"id":"work","email":"studio@example.test","name":"Studio","quota":{"quota_groups":[{"display_name":"Gemini","buckets":[{"bucket_id":"gemini-5h","window":"5h","remaining_fraction":0.62,"reset_time":"2026-12-05T09:00:00Z"},{"bucket_id":"gemini-weekly","window":"weekly","remaining_fraction":0.81}]},{"display_name":"Claude / GPT","buckets":[{"bucket_id":"3p-5h","window":"5h","remaining_fraction":0.31}]}]}},{"id":"home","email":"personal-account-with-a-very-long-name@example.test"}],"current_account_id":"work"}
        """#.utf8)
        let local = AntigravityStore(defaults: defaults, cacheURL: nil, readKey: { _ in nil }, saveKey: { _,_ in },
                                     list: { _ in try AntigravityAccountDirectory.decode(fixture) })
        try await local.connect(port: 8045, key: "fixture")
        let codex = TokenStore(poolURL: root.appendingPathComponent("pool.json"), authURL: root.appendingPathComponent("auth.json"), autoLoad: false)
        let tasks = TaskCenterService(repository: TaskActivityRepository(sessionsURL: root, legacyStatusURL: root.appendingPathComponent("legacy.json")), notificationService: TaskNotificationService(), now: Date.init)
        for platform in UsagePlatform.allCases {
            defaults.set(platform.rawValue, forKey: "viewedUsagePlatform")
            let content = MenuBarView(liveUpdates: false, antigravity: local)
                .environmentObject(codex).environmentObject(OAuthManager.shared)
                .environmentObject(LanguageSettings.shared).environmentObject(RefreshFrequencySettings.shared)
                .environmentObject(QuotaDisplaySettings.shared).environmentObject(tasks)
                .environmentObject(CodexHookInstallerService.shared).environmentObject(AppUpdateService.shared)
                .defaultAppStorage(defaults)
            let host = NSHostingView(rootView: content)
            let size = host.fittingSize
            #expect(abs(size.width - PopupLayout.width) <= 1)
            #expect(size.height > 300 && size.height < 710)
            if let path = ProcessInfo.processInfo.environment["CODEX_BAR_QA_CAPTURES"] {
                let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.setFrameOrigin(NSPoint(x: -10000, y: 10))
                window.contentView = host
                window.orderBack(nil)
                host.frame = NSRect(origin: .zero, size: size)
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(300))
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let image = try #require(bitmap.representation(using: .png, properties: [:]))
                try image.write(to: URL(fileURLWithPath: path).appendingPathComponent(platform.rawValue + ".png"))
                window.orderOut(nil)
            }
        }
    }
}

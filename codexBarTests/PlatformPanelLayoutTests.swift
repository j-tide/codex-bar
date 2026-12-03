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
        let first = try #require(AntigravityLoginIdentity("studio@example.test"))
        let second = try #require(AntigravityLoginIdentity("personal-account-with-a-very-long-name@example.test"))
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(first, at: Date())
        try library.remember(second, at: Date())
        let quota = try JSONDecoder().decode(AntigravityQuota.self, from: Data(#"{"quota_groups":[{"display_name":"Gemini","buckets":[{"bucket_id":"gemini-5h","window":"5h","remaining_fraction":0.62},{"bucket_id":"gemini-weekly","window":"weekly","remaining_fraction":0.81}]}]}"#.utf8))
        try library.setQuota(quota, for: first)
        let local = AntigravityStore(library: library, desktop: TestAntigravityDesktop(.signedIn(first)))
        await local.checkDesktop(interactive: false)
        let codex = TokenStore(poolURL: root.appendingPathComponent("pool.json"), authURL: root.appendingPathComponent("auth.json"), autoLoad: false)
        let tasks = TaskCenterService(repository: TaskActivityRepository(sessionsURL: root, legacyStatusURL: root.appendingPathComponent("legacy.json")), notificationService: TaskNotificationService(), now: Date.init)
        func content(antigravity: AntigravityStore) -> some View {
            MenuBarView(liveUpdates: false, antigravity: antigravity)
                .environmentObject(codex).environmentObject(OAuthManager.shared)
                .environmentObject(LanguageSettings.shared).environmentObject(RefreshFrequencySettings.shared)
                .environmentObject(QuotaDisplaySettings.shared).environmentObject(tasks)
                .environmentObject(CodexHookInstallerService.shared).environmentObject(AppUpdateService.shared)
                .defaultAppStorage(defaults)
        }

        for platform in UsagePlatform.allCases {
            defaults.set(platform.rawValue, forKey: "viewedUsagePlatform")
            let host = NSHostingView(rootView: content(antigravity: local))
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

        defaults.set(UsagePlatform.antigravity.rawValue, forKey: "viewedUsagePlatform")
        let disconnected = AntigravityStore(library: .init(file: nil), desktop: TestAntigravityDesktop(.signedOut))
        let connectedSize = NSHostingView(rootView: content(antigravity: local)).fittingSize
        let disconnectedSize = NSHostingView(rootView: content(antigravity: disconnected)).fittingSize
        #expect(abs(disconnectedSize.width - connectedSize.width) <= 1)
        #expect(disconnectedSize.height < connectedSize.height)

        let bothGroups = try AntigravityNativeQuota.statusLine(
            Data(#"{"email":"test@example.test","quota":{"gemini-5h":{"remaining_fraction":0.63},"gemini-weekly":{"remaining_fraction":0.75},"3p-5h":{"remaining_fraction":1},"3p-weekly":{"remaining_fraction":0.19}}}"#.utf8),
            sampled: .now).quota
        var threeAccountHeights: [CGFloat] = []
        for count in [3, 12] {
            let pool = AntigravityAccountLibrary(file: nil)
            for i in 0..<count {
                let id = try #require(AntigravityLoginIdentity("user\(i)@example.test"))
                try pool.remember(id, at: .now)
                try pool.setQuota(bothGroups, for: id)
            }
            let store = AntigravityStore(library: pool, desktop: TestAntigravityDesktop(.unavailable))
            let heights = [CGFloat(660), 900].map { height in
                NSHostingView(rootView: content(antigravity: store).environment(\.popupAvailableHeight, height)).fittingSize.height
            }
            #expect(heights[0] <= 660 && heights[1] <= 900)
            if count == 3 { threeAccountHeights = heights }
            else { #expect(heights == threeAccountHeights) }
        }
    }
}

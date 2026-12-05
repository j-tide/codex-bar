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
            .environmentObject(QuotaDisplaySettings.shared)
            .frame(height: 190))
        #expect(abs(view.fittingSize.width - PopupLayout.columnWidth) <= 1)
    }

    @Test func switchingToAntigravityRevealsTheQuotaBar() async throws {
        let email = "quota@example.test"
        let identity = try #require(AntigravityLoginIdentity(email))
        let now = Date()
        let reading = try AntigravityNativeQuota.statusLine(
            Data(#"{"email":"\#(email)","quota":{"gemini-weekly":{"remaining_fraction":0.55}}}"#.utf8), sampled: now
        )
        let library = AntigravityAccountLibrary(file: nil)
        try library.remember(identity, at: now)
        try library.setQuota(reading.quota, for: identity)
        let store = AntigravityStore(library: library, desktop: TestAntigravityDesktop(.signedIn(identity)),
                                     quotaSource: FixedQuotaSource(reading: reading), now: { now })
        await store.refresh(force: true)

        func content(platform: UsagePlatform, reduceMotion: Bool = false) -> some View {
            Group {
                if platform == .antigravity { AntigravityPanel(store: store, now: now) }
            }
            .frame(width: PopupLayout.columnWidth, height: 190)
            .background(.white)
            .environment(\.colorScheme, .light)
            .environment(\.popupLiveUpdates, true)
            .environment(\.popupReduceMotion, reduceMotion)
            .environmentObject(LanguageSettings.shared)
            .environmentObject(QuotaDisplaySettings.shared)
        }

        let host = NSHostingView(rootView: content(platform: .antigravity, reduceMotion: true))
        let bounds = NSRect(x: 0, y: 0, width: PopupLayout.columnWidth, height: 190)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        let targetWidth = try greenBarWidth(in: host)
        try #require(targetWidth > 40)

        host.rootView = content(platform: .codex)
        host.layoutSubtreeIfNeeded()
        host.rootView = content(platform: .antigravity)
        #expect(try greenBarWidth(in: host) < targetWidth / 4)

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(4)
        var width = 0
        var sawPartialFill = false
        while width < targetWidth - 2, clock.now < deadline {
            try await Task.sleep(for: .milliseconds(35))
            width = try greenBarWidth(in: host)
            if width > targetWidth / 4, width < targetWidth - 2 { sawPartialFill = true }
        }
        #expect(sawPartialFill)
        #expect(abs(width - targetWidth) <= 2)
    }

    private func greenBarWidth(in view: NSView) throws -> Int {
        view.layoutSubtreeIfNeeded()
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        var longest = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
            var run = 0
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                // The quota row uses a translucent fill, composited over the white fixture.
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                   color.greenComponent > color.redComponent + 0.06,
                   color.greenComponent > color.blueComponent + 0.025 {
                    run += 2
                    longest = max(longest, run)
                } else {
                    run = 0
                }
            }
        }
        return longest
    }

    private struct FixedQuotaSource: AntigravityQuotaSource {
        let reading: AntigravityQuotaObservation

        nonisolated func read(expected: AntigravityLoginIdentity?, openDesktop: Bool) async throws -> AntigravityQuotaObservation {
            reading
        }
    }
}

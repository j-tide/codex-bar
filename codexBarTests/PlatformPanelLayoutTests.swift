import AppKit
import Foundation
import SwiftUI
import Testing
@testable import codexAppBar

@MainActor
struct PlatformPanelLayoutTests {
    @Test func countdownDoesNotIncreaseTheQuotaRowHeight() {
        let now = Date()
        func height(resetAt: Date?) -> CGFloat {
            NSHostingView(rootView:
                AccountQuotaBar(label: "7d", usedPercent: 32, resetAt: resetAt, now: now, reveal: 1)
                    .environmentObject(QuotaDisplaySettings.shared)
                    .frame(width: 140)
            ).fittingSize.height
        }
        #expect(height(resetAt: now.addingTimeInterval(237_600)) == height(resetAt: nil))
        #expect(height(resetAt: now.addingTimeInterval(-60)) == height(resetAt: nil))
    }

    @Test func accountQuotaColorsUseTheRemainingThresholds() {
        #expect(CodexStatusPalette.accountQuotaColor(remainingPercent: 50) == CodexStatusPalette.ok)
        #expect(CodexStatusPalette.accountQuotaColor(remainingPercent: 49) == CodexStatusPalette.warning)
        #expect(CodexStatusPalette.accountQuotaColor(remainingPercent: 20) == CodexStatusPalette.warning)
        #expect(CodexStatusPalette.accountQuotaColor(remainingPercent: 19) == CodexStatusPalette.danger)
    }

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
        let quota = try AntigravityNativeQuota.statusLine(
            Data(#"{"email":"studio@example.test","quota":{"gemini-5h":{"remaining_fraction":0.95,"reset_in_seconds":15150},"gemini-weekly":{"remaining_fraction":0.08,"reset_in_seconds":237630},"3p-5h":{"remaining_fraction":1,"reset_in_seconds":0},"3p-weekly":{"remaining_fraction":0.42,"reset_in_seconds":500430}}}"#.utf8),
            sampled: .now
        ).quota
        try library.setQuota(quota, for: first)
        try library.setSubscriptionValidThrough(Date().addingTimeInterval(86400 * 30), for: first)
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

        if let path = ProcessInfo.processInfo.environment["CODEX_BAR_QA_CAPTURES"] {
            let now = Date()
            func capture<Content: View>(_ content: Content, name: String) throws {
                let preview = ImageRenderer(content: content
                    .padding(10)
                    .frame(width: PopupLayout.columnWidth - 28)
                    .background(PopupLayout.background, in: RoundedRectangle(cornerRadius: 8))
                    .environment(\.colorScheme, .light)
                    .environment(\.popupLiveUpdates, false)
                    .environmentObject(LanguageSettings.shared)
                    .environmentObject(QuotaDisplaySettings.shared))
                preview.scale = 2
                let bitmap = NSBitmapImageRep(cgImage: try #require(preview.cgImage))
                let image = try #require(bitmap.representation(using: .png, properties: [:]))
                try image.write(to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
            }
            try capture(AccountQuotaDetails(sections: quota.displayRows.cardSections(pinnedGroup: "gemini") { _ in }, now: now, reveal: 1), name: "antigravity-quota")

            let plus = TokenAccount(email: "plus@example.test", accountId: "plus", planType: "plus",
                                    fiveHourUsedPercent: 58, fiveHourResetAt: now.addingTimeInterval(2_130),
                                    weeklyUsedPercent: 12, weeklyResetAt: now.addingTimeInterval(237_630), isActive: true)
            let pro = TokenAccount(email: "pro@example.test", accountId: "pro", planType: "pro",
                                   weeklyUsedPercent: 89, weeklyResetAt: now.addingTimeInterval(-60))
            try capture(VStack(spacing: 7) {
                ForEach([plus, pro]) { account in
                    AccountCard.codex(account: account, isActive: account.isActive, now: now,
                                   isRefreshing: false, showsDetails: true,
                                   onActivate: {}, onRefresh: {}, onReauth: {}, onDelete: {})
                }
            }, name: "codex-quota")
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
        let switchingLibrary = AntigravityAccountLibrary(file: nil)
        let third = try #require(AntigravityLoginIdentity("third@example.test"))
        for identity in [first, second, third] {
            try switchingLibrary.remember(identity, at: .now)
        }
        try switchingLibrary.setQuota(bothGroups, for: first)
        var finishSwitch: CheckedContinuation<Void, Never>?
        let switchingDesktop = TestAntigravityDesktop(.signedIn(first))
        let switchingStore = AntigravityStore(library: switchingLibrary, desktop: switchingDesktop,
                                             switchWithTools: { _ in await withCheckedContinuation { finishSwitch = $0 } })
        await switchingStore.checkDesktop(interactive: false)
        func switchingPanelHeight() -> CGFloat {
            NSHostingView(rootView: content(antigravity: switchingStore).environment(\.popupAvailableHeight, 900)).fittingSize.height
        }
        let beforeSwitch = switchingPanelHeight()
        let pendingSwitch = Task { await switchingStore.switchAccount(to: second) }
        while finishSwitch == nil { await Task.yield() }
        #expect(switchingStore.login == .switching(second))
        #expect(switchingStore.currentAccount?.identity == first)
        #expect(abs(switchingPanelHeight() - beforeSwitch) <= 1)
        await switchingDesktop.show(.signedIn(second))
        finishSwitch?.resume()
        await pendingSwitch.value
        #expect(switchingStore.currentAccount?.identity == second)
        #expect(abs(switchingPanelHeight() - beforeSwitch) <= 1)

        let twoAccountPool = AntigravityAccountLibrary(file: nil)
        let twoA = try #require(AntigravityLoginIdentity("first@example.test"))
        let twoB = try #require(AntigravityLoginIdentity("second@example.test"))
        try twoAccountPool.remember(twoA, at: .now)
        try twoAccountPool.remember(twoB, at: .now)
        try twoAccountPool.setQuota(bothGroups, for: twoA)
        try twoAccountPool.setQuota(bothGroups, for: twoB)
        let twoStore = AntigravityStore(library: twoAccountPool, desktop: TestAntigravityDesktop(.signedIn(twoA)))
        await twoStore.checkDesktop(interactive: false)
        let constrainedHeight = NSHostingView(
            rootView: content(antigravity: twoStore).environment(\.popupAvailableHeight, 620)
        ).fittingSize.height
        #expect(constrainedHeight <= 620)
        let panelFit = NSHostingView(
            rootView: AntigravityPanel(store: twoStore)
                .environmentObject(LanguageSettings.shared)
                .environmentObject(QuotaDisplaySettings.shared)
                .frame(width: PopupLayout.columnWidth, height: 280)
        ).fittingSize.height
        #expect(abs(panelFit - 280) <= 1)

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

    @Test func compactBackupRowsAndThreeToFourAccountsFitWithoutClipping() async throws {
        let bothGroups = try AntigravityNativeQuota.statusLine(
            Data(#"{"email":"test@example.test","quota":{"gemini-5h":{"remaining_fraction":0.84},"gemini-weekly":{"remaining_fraction":0.52},"3p-5h":{"remaining_fraction":1},"3p-weekly":{"remaining_fraction":0.99}}}"#.utf8),
            sampled: .now).quota
        let groups = bothGroups.groups ?? []
        let gemini = try #require(groups.first { $0.id == "gemini" })
        let claude = try #require(groups.first { $0.id == "3p" })

        let geminiRemaining = AntigravityPanel.compactGroupSummary(for: gemini, amountMode: .remaining)
        #expect(geminiRemaining.label == "G")
        #expect(geminiRemaining.percentText == "52%")
        let geminiUsed = AntigravityPanel.compactGroupSummary(for: gemini, amountMode: .used)
        #expect(geminiUsed.percentText == "48%")

        let claudeRemaining = AntigravityPanel.compactGroupSummary(for: claude, amountMode: .remaining)
        #expect(claudeRemaining.label == "C")
        #expect(claudeRemaining.percentText == "99%")

        for count in [3, 4] {
            let pool = AntigravityAccountLibrary(file: nil)
            let active = try #require(AntigravityLoginIdentity("active@example.test"))
            for i in 0..<count {
                let id = i == 0 ? active : try #require(AntigravityLoginIdentity("backup\(i)@example.test"))
                try pool.remember(id, at: .now)
                try pool.setQuota(bothGroups, for: id)
            }
            let store = AntigravityStore(library: pool, desktop: TestAntigravityDesktop(.signedIn(active)))
            await store.checkDesktop(interactive: false)
            let fit = NSHostingView(
                rootView: AntigravityPanel(store: store)
                    .environmentObject(LanguageSettings.shared)
                    .environmentObject(QuotaDisplaySettings.shared)
                    .frame(width: PopupLayout.columnWidth, height: 250)
            ).fittingSize
            #expect(abs(fit.width - PopupLayout.columnWidth) <= 1)
            #expect(abs(fit.height - 250) <= 1)
        }
    }

    @Test func antigravityCardToggleAffordanceAndExpandedBinding() async throws {
        let bothGroups = try AntigravityNativeQuota.statusLine(
            Data(#"{"email":"test@example.test","quota":{"gemini-5h":{"remaining_fraction":0.84},"gemini-weekly":{"remaining_fraction":0.52},"3p-5h":{"remaining_fraction":1},"3p-weekly":{"remaining_fraction":0.99}}}"#.utf8),
            sampled: .now).quota

        let active = try #require(AntigravityLoginIdentity("active@example.test"))
        let backup = try #require(AntigravityLoginIdentity("backup@example.test"))
        let backup2 = try #require(AntigravityLoginIdentity("backup2@example.test"))

        #expect(!AntigravityPanel.canToggleDetails(isCurrent: true, compact: true))
        #expect(!AntigravityPanel.canToggleDetails(isCurrent: true, compact: false))
        #expect(!AntigravityPanel.canToggleDetails(isCurrent: false, compact: false))
        #expect(AntigravityPanel.canToggleDetails(isCurrent: false, compact: true))

        let pool = AntigravityAccountLibrary(file: nil)
        for id in [active, backup, backup2] {
            try pool.remember(id, at: .now)
            try pool.setQuota(bothGroups, for: id)
        }
        let store = AntigravityStore(library: pool, desktop: TestAntigravityDesktop(.signedIn(active)))
        await store.checkDesktop(interactive: false)

        var expanded: String? = backup.email
        let binding = Binding<String?>(get: { expanded }, set: { expanded = $0 })
        for targetHeight in [CGFloat(320), 250] {
            let panel = AntigravityPanel(store: store, expandedAccountID: binding)
                .environmentObject(LanguageSettings.shared)
                .environmentObject(QuotaDisplaySettings.shared)
                .frame(width: PopupLayout.columnWidth, height: targetHeight)
            let size = NSHostingView(rootView: panel).fittingSize
            #expect(abs(size.width - PopupLayout.columnWidth) <= 1)
            #expect(abs(size.height - targetHeight) <= 1)
            expanded = nil
        }
    }
}

import AppKit
import SwiftUI
import XCTest
@testable import codexAppBar

@MainActor
final class CompactPopoverTests: XCTestCase {
    func testTaskMetadataUsesHookCompatibleHash() {
        XCTAssertEqual(CodexTaskMetadata.taskKey(for: "abc"),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testTitleIndexUsesLatestRenameAndToleratesPartialWrites() {
        let data = Data("""
        {"id":"thread-a","thread_name":"Original prompt"}
        {"id":"thread-b","thread_name":"Another task"}
        {"id":"thread-a","thread_name":"Renamed task","extra":"ignored"}
        {"id":"incomplete"
        """.utf8)
        let key = CodexTaskMetadata.taskKey(for: "thread-a")
        let metadata = CodexTaskMetadata.fromIndex(data, matching: [key])
        XCTAssertEqual(metadata.count, 1)
        XCTAssertEqual(metadata[key]?.title, "Renamed task")
        XCTAssertEqual(metadata[key]?.threadID, "thread-a")
    }

    func testTaskNavigationAcceptsOnlyThreadIdentifiers() {
        let id = "01a08ede-2d87-7303-85f7-a4fe79e5d964"
        XCTAssertEqual(CodexApplicationActivator.taskURL(for: id)?.absoluteString, "codex://threads/\(id)")
        XCTAssertNil(CodexApplicationActivator.taskURL(for: nil))
        XCTAssertNil(CodexApplicationActivator.taskURL(for: "../settings?run=anything"))
    }

    func testMenuBarShowsAllThreeCountsAndExpandsForMultipleDigits() {
        let now = Date()
        func snapshot(running: Int) -> TaskCenterSnapshot {
            var records = (0..<running).map { index in
                TaskActivityRecord(taskKey: "run-\(index)", eventKey: "event-\(index)", state: .running,
                    phase: .processing, projectName: "test", updatedAt: now, source: "UserPromptSubmit")
            }
            for state in [TaskActivityState.needsAttention, .ready] {
                records.append(TaskActivityRecord(taskKey: state.rawValue, eventKey: state.rawValue,
                    state: state, phase: .waitingInput, projectName: "test", updatedAt: now, source: "Stop"))
            }
            return TaskCenterSnapshot(records: records, now: now)
        }
        let small = snapshot(running: 3)
        let large = snapshot(running: 123)
        XCTAssertGreaterThan(StatusTaskCountsView.width(for: large), StatusTaskCountsView.width(for: small))
        let view = StatusTaskCountsView(frame: .zero)
        view.configure(snapshot: large, available: true)
        let strings = view.subviews.compactMap { ($0 as? StatusBarLabelView)?.stringValue }
        XCTAssertEqual(strings.filter { $0 == "1" }.count, 2)
        XCTAssertTrue(strings.contains("123"))
        view.frame = NSRect(x: 0, y: 0, width: StatusTaskCountsView.width(for: large), height: 24)
        view.layoutSubtreeIfNeeded()
        for label in view.subviews.compactMap({ $0 as? StatusBarLabelView }) {
            XCTAssertGreaterThanOrEqual(label.frame.width, label.fittingSize.width, "Count must include native text insets")
            XCTAssertGreaterThanOrEqual(label.frame.height, label.fittingSize.height)
            XCTAssertLessThanOrEqual(label.frame.maxX, view.bounds.maxX)
        }
        view.configure(snapshot: .empty, available: false)
        XCTAssertEqual(view.subviews.compactMap { ($0 as? StatusBarLabelView)?.stringValue }.filter { $0 == "0" }.count, 3)
    }

    func testMenuBarAttentionAppearsOnlyWhenNeededAndReclaimsWidth() {
        let now = Date()
        let record = TaskActivityRecord(taskKey: "attention", eventKey: "attention", state: .needsAttention,
            phase: .waitingInput, projectName: "test", updatedAt: now, source: "test")
        let attention = TaskCenterSnapshot(records: [record], now: now)
        let view = StatusTaskCountsView(frame: NSRect(x: 0, y: 0, width: 150, height: 24))
        for (snapshot, visibleCount) in [(TaskCenterSnapshot.empty, 0), (attention, 1), (.empty, 0)] {
            view.configure(snapshot: snapshot, available: true)
            view.layoutSubtreeIfNeeded()
            XCTAssertEqual(view.subviews.compactMap { $0 as? StatusBarLabelView }.filter { !$0.isHidden }.count, visibleCount)
        }
        XCTAssertLessThan(StatusTaskCountsView.width(for: .empty), StatusTaskCountsView.width(for: attention))
    }

    func testMenuBarHidesEveryZeroStateIncludingDividerAcrossTransitions() {
        let now = Date()
        let states: [TaskActivityState] = [.needsAttention, .running, .ready]
        let view = StatusTaskCountsView(frame: NSRect(x: 0, y: 0, width: 160, height: 24))
        // Reuse the same view: disappearing groups must clear old frames/drawing.
        for mask in [7, 6, 4, 2, 1, 0, 3, 5, 0] {
            let records = states.enumerated().compactMap { index, state -> TaskActivityRecord? in
                guard mask & (1 << index) != 0 else { return nil }
                return TaskActivityRecord(taskKey: state.rawValue, eventKey: state.rawValue,
                    state: state, phase: .processing, projectName: "test", updatedAt: now, source: "Stop")
            }
            let snapshot = TaskCenterSnapshot(records: records, now: now)
            view.configure(snapshot: snapshot, available: true)
            view.layoutSubtreeIfNeeded()
            let labels = view.subviews.compactMap { $0 as? StatusBarLabelView }
            XCTAssertEqual(labels.filter { !$0.isHidden }.count, records.count)
            for label in labels where label.isHidden { XCTAssertEqual(label.frame, .zero) }
            let divider = view.layer?.sublayers?.first { $0.frame.width == 0.5 }
            XCTAssertEqual(divider?.isHidden, mask == 0)
            XCTAssertEqual(StatusTaskCountsView.width(for: snapshot) == 0, mask == 0)
        }
    }

    func testMenuBarButtonFitsVisibleContentDuringStateTransitions() throws {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try XCTUnwrap(item.button)
        button.title = ""
        button.wantsLayer = true
        let view = StatusBarCapsuleView(frame: button.bounds)
        view.autoresizingMask = [.width, .height]
        button.addSubview(view)
        let quota = [MenuQuotaLine(prefix: "", window: "7d", remainingPercent: 14, amount: .remaining)]
        let now = Date()
        let states: [TaskActivityState] = [.needsAttention, .running, .ready]
        button.postsFrameChangedNotifications = true
        let observer = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: button, queue: nil
        ) { _ in
            MainActor.assumeIsolated {
                XCTAssertEqual(view.frame, button.bounds, "Content must already fit when AppKit resizes the button")
            }
        }
        for highlighted in [false, true] {
            button.highlight(highlighted)
            for mask in [7, 2, 6, 0, 4, 1, 3, 5, 0] {
                let records = states.enumerated().compactMap { index, state -> TaskActivityRecord? in
                    guard mask & (1 << index) != 0 else { return nil }
                    return TaskActivityRecord(taskKey: state.rawValue, eventKey: state.rawValue,
                        state: state, phase: .processing, projectName: "test", updatedAt: now, source: "Stop")
                }
                let snapshot = TaskCenterSnapshot(records: records, now: now)
                view.update(in: item, iconName: "bolt.circle.fill", quotaRows: quota,
                    light: .running, snapshot: snapshot, showStatusLights: true)

                // Check immediately: AppKit may capture the button before the
                // next run-loop layout, including its highlighted replicas.
                let lastVisibleEdge = try XCTUnwrap(view.subviews.filter { !$0.isHidden }.map(\.frame.maxX).max())
                XCTAssertEqual(button.bounds.width, lastVisibleEdge + 2, accuracy: 0.01)
                XCTAssertEqual(item.length, button.bounds.width, accuracy: 0.01)
                XCTAssertEqual(view.frame, button.bounds)
                let counts = try XCTUnwrap(view.subviews.first { $0 is StatusTaskCountsView })
                let labels = counts.subviews.compactMap { $0 as? StatusBarLabelView }
                for label in labels where label.isHidden { XCTAssertEqual(label.frame, .zero) }
                if mask != 0 {
                    let countEdge = try XCTUnwrap(labels.filter { !$0.isHidden }.map(\.frame.maxX).max())
                    XCTAssertEqual(counts.bounds.width, countEdge, accuracy: 0.01)
                } else {
                    XCTAssertTrue(counts.isHidden)
                    XCTAssertEqual(counts.frame, .zero)
                }
            }
        }
        NotificationCenter.default.removeObserver(observer)
        view.update(in: item, iconName: "bolt.circle.fill", quotaRows: quota,
            light: .offline, snapshot: .empty, showStatusLights: false)
        let compactWidth = item.length
        item.length += 31
        view.update(in: item, iconName: "bolt.circle.fill", quotaRows: quota,
            light: .offline, snapshot: .empty, showStatusLights: false)
        XCTAssertEqual(item.length, compactWidth, "Repair a stale native width even when the model is unchanged")
        XCTAssertEqual(view.bounds.width, compactWidth)
    }

    func testUnchangedStatusItemSettlesAfterNativeSnapshots() throws {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try XCTUnwrap(item.button)
        button.wantsLayer = true
        let view = StatusBarCapsuleView(frame: button.bounds)
        view.autoresizingMask = [.width, .height]
        button.addSubview(view)
        let bars = try XCTUnwrap(view.subviews.compactMap { $0 as? StatusQuotaBarsView }.first)
        let counts = try XCTUnwrap(view.subviews.compactMap { $0 as? StatusTaskCountsView }.first)
        let countLabels = counts.subviews.compactMap { $0 as? StatusBarLabelView }
        XCTAssertEqual(countLabels.count, 3)
        let record = TaskActivityRecord(taskKey: "run", eventKey: "run", state: .running,
            phase: .processing, projectName: "test", updatedAt: Date(), source: "UserPromptSubmit")
        let quota = [MenuQuotaLine(prefix: "", window: "7d", remainingPercent: 53, amount: .remaining)]
        for snapshot in [TaskCenterSnapshot.empty, TaskCenterSnapshot(records: [record])] {
            view.update(in: item, iconName: "codexappbar", quotaRows: quota,
                light: .running, snapshot: snapshot, showStatusLights: true)
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            defer { NSGraphicsContext.restoreGraphicsState() }

            // Draw the real text views, including hidden labels, without waiting
            // for the system menu bar to request another snapshot.
            bars.needsDisplay = false
            bars.draw(bars.bounds)
            bars.setRows(quota)
            XCTAssertFalse(bars.needsDisplay, "An unchanged quota bar must not schedule another snapshot")
            for label in countLabels {
                let text = label.stringValue
                let color = label.textColor
                label.needsDisplay = false
                label.draw(label.bounds)
                XCTAssertFalse(label.needsDisplay, "Drawing status text must not schedule another draw")
                label.stringValue = text
                label.textColor = color
                XCTAssertFalse(label.needsDisplay, "Unchanged text and color must not schedule another draw")
            }
        }
    }

    func testMenuBarSpinnerUsesCompositorWithoutMovingCounts() async throws {
        let now = Date()
        let record = TaskActivityRecord(taskKey: "run", eventKey: "run", state: .running,
            phase: .processing, projectName: "test", updatedAt: now, source: "UserPromptSubmit")
        let snapshot = TaskCenterSnapshot(records: [record], now: now)
        let size = NSSize(width: StatusTaskCountsView.width(for: snapshot), height: 24)
        var reduceMotion = false
        let view = StatusTaskCountsView(frame: NSRect(origin: .zero, size: size), reduceMotion: { reduceMotion })
        let window = showTestWindow(containing: view, size: size)
        defer { view.configure(snapshot: .empty, available: true); window.orderOut(nil) }
        view.configure(snapshot: snapshot, available: true)
        view.layoutSubtreeIfNeeded()
        let frames = view.subviews.map(\.frame)
        let host = try XCTUnwrap(view.layer?.sublayers?.first(where: { $0.name == "status-ring-host" }))
        let rotating = try XCTUnwrap(host.sublayers?.first(where: { $0.name == "status-ring-rotation" }))
        let animation = try XCTUnwrap(rotating.animation(forKey: "codexbar.status-ring.rotation") as? CABasicAnimation)
        XCTAssertEqual(animation.keyPath, "transform.rotation.z")
        XCTAssertEqual(animation.duration, 1.4)
        XCTAssertEqual(animation.repeatCount, .infinity)
        try await Task.sleep(for: .milliseconds(100))
        let before = try XCTUnwrap(rotating.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double)
        // Presentation values are synchronized to the client at run-loop commits.
        try await Task.sleep(for: .milliseconds(200))
        let after = try XCTUnwrap(rotating.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double)
        XCTAssertNotEqual(before, after, "The compositor animation advances without changing layout")
        view.configure(snapshot: snapshot, available: true)
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(frames, view.subviews.map(\.frame))
        XCTAssertEqual(rotating.bounds, CGRect(x: 0, y: 0, width: 11, height: 11))
        XCTAssertEqual(rotating.position, CGPoint(x: 5.5, y: 5.5))
        reduceMotion = true
        view.configure(snapshot: snapshot, available: true)
        XCTAssertNil(rotating.animation(forKey: "codexbar.status-ring.rotation"))
        reduceMotion = false
        view.configure(snapshot: snapshot, available: true)
        XCTAssertNotNil(rotating.animation(forKey: "codexbar.status-ring.rotation"))
        view.configure(snapshot: .empty, available: true)
        XCTAssertNil(rotating.animation(forKey: "codexbar.status-ring.rotation"))
    }

    func testUnreadCompletionsPersistAndNewTurnsBecomeUnread() throws {
        let suite = "codexbar.unread-tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func record(_ event: String, state: TaskActivityState = .ready, source: String = "Stop") -> TaskActivityRecord {
            TaskActivityRecord(taskKey: "task", eventKey: event, state: state, phase: .waitingInput,
                               projectName: "codexbar", updatedAt: Date(), source: source)
        }
        let readState = TaskReadState(defaults: defaults)
        XCTAssertTrue(readState.visibleRecords(from: [record("old")]).isEmpty, "Clear already-seen backlog once")
        XCTAssertEqual(readState.visibleRecords(from: [record("new")]).count, 1)
        XCTAssertTrue(readState.visibleRecords(from: [record("new")], knownTaskKeys: []).isEmpty,
                      "Unresolved hook completions must not create phantom unread tasks")
        XCTAssertEqual(readState.visibleRecords(from: [record("new")], knownTaskKeys: ["task"]).count, 1,
                       "A delayed metadata lookup must not mark a real completion as read")
        readState.markRead(record("new"))
        XCTAssertTrue(readState.visibleRecords(from: [record("new")]).isEmpty)
        _ = readState.visibleRecords(from: [])
        let restored = TaskReadState(defaults: defaults)
        XCTAssertTrue(restored.visibleRecords(from: [record("new")]).isEmpty, "Read state survives restart and partial loads")
        XCTAssertEqual(restored.visibleRecords(from: [record("next")]).count, 1)
        XCTAssertEqual(restored.visibleRecords(from: [record("run", state: .running, source: "UserPromptSubmit")]).count, 1)
        for source in ["SessionStart", "Interrupt", "SessionEnd"] {
            XCTAssertTrue(restored.visibleRecords(from: [record("other", source: source)]).isEmpty)
        }
    }

    func testOpeningMetricsAndHeatmapAnimateToStableContent() async throws {
        let size = NSSize(width: 250, height: 180)
        func content(liveUpdates: Bool) -> some View {
            VStack {
                AnimatedMetric(value: 117).font(.system(size: 28))
                ContributionHeatmap(daily: [:], weeks: 8)
            }
            .padding(20).frame(width: size.width, height: size.height)
            .background(Color.white).foregroundStyle(.black)
            .environment(\.popupLiveUpdates, liveUpdates)
            .environment(\.popupReduceMotion, false)
        }
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: size.width * 2, height: size.height))
        let settledHost = NSHostingView(rootView: content(liveUpdates: false))
        settledHost.frame = NSRect(origin: .zero, size: size)
        canvas.addSubview(settledHost)
        let window = showTestWindow(containing: canvas, size: canvas.bounds.size)
        defer { window.orderOut(nil) }
        func capture(_ host: NSView) throws -> Data {
            host.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        }

        let settled = try capture(settledHost)
        let animatedHost = NSHostingView(rootView: content(liveUpdates: true))
        animatedHost.frame = NSRect(x: size.width, y: 0, width: size.width, height: size.height)
        canvas.addSubview(animatedHost)
        let first = try capture(animatedHost)
        XCTAssertNotEqual(first, settled, "Opening must start before the heatmap is fully revealed")

        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(6)
        var current = first
        while current != settled, clock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
            current = try capture(animatedHost)
        }
        XCTAssertEqual(current, settled, "Entrance must reach the same content as a settled popover")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(try capture(animatedHost), settled, "Entrance must stay settled")
    }

    private func showTestWindow(containing view: NSView, size: NSSize) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.center()
        window.orderFrontRegardless()
        return window
    }

    func testManyAccountsKeepPopoverHeightBounded() throws {
        let suite = "tests.codex.account-layout.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(UsagePlatform.codex.rawValue, forKey: "viewedUsagePlatform")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let date = Date()
        let sessions = root.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        for index in 0..<6 {
            let key = CodexTaskMetadata.taskKey(for: "preview-\(index)")
            let record = TaskActivityRecord(taskKey: key, eventKey: "preview-\(index)",
                state: index == 0 ? .needsAttention : index < 4 ? .running : .ready,
                phase: index == 0 ? .waitingInput : index == 2 ? .compacting : .processing,
                projectName: ["codexbar", "codexbar", "llmops", "fund-pulse", "codexbar", "llmops"][index],
                updatedAt: date.addingTimeInterval(-Double(index)), source: index == 0 ? "Stop" : "UserPromptSubmit")
            try JSONEncoder().encode(record).write(to: sessions.appendingPathComponent(key + ".json"))
        }
        let tasks = TaskCenterService(repository: TaskActivityRepository(sessionsURL: sessions,
            legacyStatusURL: root.appendingPathComponent("legacy.json")), notificationService: TaskNotificationService(), now: Date.init)
        tasks.refresh()
        defer { tasks.stop() }
        XCTAssertEqual(tasks.snapshot.records.count, 6)
        var heights: [CGFloat] = []
        for count in [1, 2, 12, 100] {
            var accounts: [TokenAccount] = []
            for index in 0..<count {
                var account = TokenAccount(email: "person\(index)@example.com", accountId: "user-\(index)",
                    chatgptAccountId: "workspace-\(index)", planType: index == 0 ? "pro" : "plus")
                account.isActive = index == 0
                account.weeklyUsedPercent = Double(index == 0 ? 3 : (index * 7) % 100)
                account.weeklyResetAt = date.addingTimeInterval(6 * 86400)
                account.lastChecked = date
                account.rateLimitResetCreditsAvailableCount = index % 3
                if index > 0 { account.fiveHourUsedPercent = Double(index); account.fiveHourResetAt = date.addingTimeInterval(18000) }
                accounts.append(account)
            }
            let poolURL = root.appendingPathComponent("pool-\(count).json")
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(TokenPool(accounts: accounts)).write(to: poolURL)
            let store = TokenStore(poolURL: poolURL, authURL: root.appendingPathComponent("auth.json"))
            XCTAssertEqual(store.accounts.count, count)
            let content = MenuBarView(liveUpdates: false)
                .defaultAppStorage(defaults)
                .environmentObject(store).environmentObject(OAuthManager.shared)
                .environmentObject(LanguageSettings.shared).environmentObject(RefreshFrequencySettings.shared)
                .environmentObject(QuotaDisplaySettings.shared).environmentObject(tasks)
                .environmentObject(CodexHookInstallerService.shared).environmentObject(AppUpdateService.shared)
                .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.nsImage)
            heights.append(image.size.height)
            XCTAssertEqual(image.size.width, PopupLayout.width, accuracy: 0.5)
            XCTAssertLessThan(image.size.height, 710)
            if count == 2 || count == 12 {
                // ImageRenderer omits AppKit-backed controls and scroll views; capture the native host.
                let host = NSHostingView(rootView: content)
                let window = NSWindow(contentRect: NSRect(x: -10000, y: 0, width: image.size.width, height: image.size.height),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = host
                window.orderBack(nil)
                host.setFrameSize(image.size)
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.1))
                host.displayIfNeeded()
                let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                    .write(to: URL(fileURLWithPath: "/tmp/codexbar-compact-popover-\(count).png"))
                window.orderOut(nil)
            }
        }
        XCTAssertEqual(heights.min(), heights.max(), "Account count must not enlarge the popover")
    }
}

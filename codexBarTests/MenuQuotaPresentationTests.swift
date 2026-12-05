import AppKit
import SwiftUI
import Testing
@testable import codexAppBar

@MainActor
struct MenuQuotaPresentationTests {
    @Test func menuReadsThePersistedHeaderSelectionAfterEachSwitch() throws {
        let domain = "tests.platform-selection.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let header = AppStorage(wrappedValue: UsagePlatform.codex, UsagePlatform.selectionKey, store: defaults)
        for platform in [UsagePlatform.antigravity, .codex] {
            header.wrappedValue = platform
            #expect(UsagePlatform.selected(in: defaults) == platform)
            let reopened = try #require(UserDefaults(suiteName: domain))
            #expect(UsagePlatform.selected(in: reopened) == platform)
        }
    }

    @Test func oldMenuPinDoesNotOverrideTheHeaderOrItsDefault() throws {
        let domain = "tests.legacy-menu-pin.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set("antigravity", forKey: "quotaMenuSource")
        #expect(UsagePlatform.selected(in: defaults) == .codex)
        defaults.set("unknown-platform", forKey: UsagePlatform.selectionKey)
        #expect(UsagePlatform.selected(in: defaults) == .codex)
        defaults.set("antigravity", forKey: UsagePlatform.selectionKey)
        defaults.set("codex", forKey: "quotaMenuSource")
        #expect(UsagePlatform.selected(in: defaults) == .antigravity)
    }

    @Test func twoBarsReserveSpaceForMissingExtremeAndStalePercentages() {
        let samples: [Double?] = [nil, 0, 0.25, 83, 99.75, 100]
        let view = StatusQuotaBarsView(frame: .zero)
        let widths = samples.map { sample in
            view.setRows([.init(prefix: "A", window: "G·5h", remainingPercent: sample, amount: .remaining, isStale: true),
                          .init(prefix: "A", window: "G·7d", remainingPercent: nil, amount: .remaining)])
            return view.contentWidth
        }
        #expect(Set(widths).count == 1)
    }

    @Test func twoBarsExposeTheirValuesToAccessibility() {
        let view = StatusQuotaBarsView(frame: NSRect(x: 0, y: 0, width: 110, height: 22))
        view.setRows([.init(prefix: "A", window: "G·5h", remainingPercent: 38, amount: .remaining),
                      .init(prefix: "A", window: "G·7d", remainingPercent: nil, amount: .remaining)])
        #expect(view.accessibilityValue() as? String == "A G·5h 38%, A G·7d —")
        view.setRows([])
        #expect(!view.isAccessibilityElement())
    }

    @Test func nativeTracksAlignAndFillFromTheReadingWhenTheModeChanges() throws {
        let view = StatusQuotaBarsView(frame: NSRect(x: 0, y: 0, width: 115, height: 24))
        let full = MenuQuotaLine(prefix: "A", window: "G·7d", remainingPercent: 100, amount: .remaining)
        let part = MenuQuotaLine(prefix: "A", window: "G·5h", remainingPercent: 25.5, amount: .remaining)
        view.setRows([part, full])
        view.layoutSubtreeIfNeeded()
        let fills = try #require(view.layer?.sublayers?.filter { $0.name == "quota-fill" })
        try #require(fills.count == 2)
        let trackWidth = fills[1].bounds.width
        #expect(trackWidth > 0 && abs(fills[0].bounds.width / trackWidth - 0.255) < 0.001)
        #expect(fills[0].position.x == fills[1].position.x && fills[0].position.y > fills[1].position.y)
        let color = fills[0].backgroundColor

        view.setRows([.init(prefix: "A", window: "G·5h", remainingPercent: 25.5, amount: .used, isStale: true),
                      .init(prefix: "A", window: "G·7d", remainingPercent: nil, amount: .used)])
        #expect(abs(fills[0].bounds.width / trackWidth - 0.745) < 0.001 && fills[0].backgroundColor == color)
        #expect(fills[0].opacity < 1 && fills[1].isHidden && fills[1].bounds.isEmpty)
        #expect(view.rows.map(\.value) == ["75%*", "—"])

        view.setRows([.init(prefix: "", window: "7d", remainingPercent: 0, amount: .remaining)])
        #expect(!fills[0].isHidden && fills[0].bounds.width == 0 && fills[1].isHidden)
        #expect(view.accessibilityValue() as? String == "7d 0%")
    }

    @Test func providerMenuImagesUseOfficialSharpEqualHeightMarks() throws {
        let openAI = CodexBrandMark.openAIMenuImage
        let antigravity = CodexBrandMark.antigravityMenuImage

        #expect(openAI.isTemplate)
        #expect(!antigravity.isTemplate)
        #expect(openAI.size == NSSize(width: 16, height: 16))
        #expect(antigravity.size == NSSize(width: 16, height: 16))
        #expect(openAI.accessibilityDescription == "OpenAI")
        #expect(antigravity.accessibilityDescription == "Antigravity")

        let openAIMetrics = try renderMetrics(for: openAI)
        let antigravityMetrics = try renderMetrics(for: antigravity)

        #expect((54...58).contains(openAIMetrics.visibleHeight))
        #expect((54...58).contains(antigravityMetrics.visibleHeight))
        #expect(abs(openAIMetrics.visibleHeight - antigravityMetrics.visibleHeight) <= 2)
        #expect((0.15...0.55).contains(openAIMetrics.coverageRatio))
        #expect(antigravityMetrics.maxChroma > 0.35)
    }

    private func renderMetrics(for image: NSImage) throws -> (visibleHeight: Int, coverageRatio: Double, maxChroma: Double) {
        let size = 64
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()

        var minY = size
        var maxY = -1
        var covered = 0
        var maxChroma = 0.0
        for y in 0..<size {
            for x in 0..<size {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                if color.alphaComponent > 0.05 {
                    covered += 1
                    minY = min(minY, y)
                    maxY = max(maxY, y)
                    let high = max(color.redComponent, color.greenComponent, color.blueComponent)
                    let low = min(color.redComponent, color.greenComponent, color.blueComponent)
                    maxChroma = max(maxChroma, high - low)
                }
            }
        }
        let visibleHeight = maxY >= minY ? (maxY - minY + 1) : 0
        return (visibleHeight, Double(covered) / Double(size * size), maxChroma)
    }

    @Test func singleDualAndEmptyQuotaStatesKeepStableMenuBarWidth() {
        let view = StatusQuotaBarsView(frame: .zero)
        let states: [[MenuQuotaLine]] = [
            [.init(prefix: "", window: "5h", remainingPercent: 85, amount: .remaining),
             .init(prefix: "", window: "7d", remainingPercent: 49, amount: .remaining)],
            [.init(prefix: "", window: "7d", remainingPercent: nil, amount: .remaining)],
            [.init(prefix: "", window: "5h", remainingPercent: 60, amount: .remaining),
             .init(prefix: "", window: "7d", remainingPercent: 70, amount: .remaining)],
        ]
        let widths = states.map { rows in
            view.setRows(rows)
            return view.contentWidth
        }
        #expect(widths.allSatisfy { $0 > 0 })
        #expect(Set(widths).count == 1)

        view.setRows([])
        #expect(view.contentWidth == 0)
    }

    @Test func emptyPillHugsStatusTextAndShrinksMenuBarWidth() {
        let view = StatusQuotaBarsView(frame: .zero)
        let font = NSFont.systemFont(ofSize: 10, weight: .medium)
        let emptyRow = [MenuQuotaLine(prefix: "", window: "", remainingPercent: nil, amount: .remaining)]

        for status in ["未登录", "正在获取", "正在刷新", "Fetching…", "Refreshing…"] {
            view.setRows(emptyRow, emptyStateText: status)
            let expectedContentWidth = StatusQuotaBarsView.emptyPillContentWidth(for: status)
            #expect(view.contentWidth == expectedContentWidth)

            let bounds = NSRect(x: 0, y: 0, width: view.contentWidth, height: 22)
            let rect = StatusQuotaBarsView.emptyPillRect(for: status, font: font, in: bounds)
            let expectedTextWidth = ceil((status as NSString).size(withAttributes: [.font: font]).width)
            #expect(rect.minX == 1)
            #expect(rect.width == expectedTextWidth + 12)
            #expect(rect.maxX == view.contentWidth - 1)
        }

        view.setRows(emptyRow, emptyStateText: "正在获取")
        #expect(view.emptyStateText == "正在获取")
        #expect(view.accessibilityValue() as? String == "正在获取")
        view.setRows(emptyRow, emptyStateText: "正在刷新")
        let refreshingWidth = view.contentWidth
        #expect(view.emptyStateText == "正在刷新")
        #expect(view.accessibilityValue() as? String == "正在刷新")

        view.setRows([
            .init(prefix: "", window: "5h", remainingPercent: 80, amount: .remaining),
            .init(prefix: "", window: "7d", remainingPercent: 90, amount: .remaining),
        ])
        let barsWidth = view.contentWidth
        #expect(barsWidth > refreshingWidth)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        guard let button = item.button else {
            Issue.record("Expected status item button")
            return
        }
        let capsule = StatusBarCapsuleView(frame: button.bounds)
        capsule.autoresizingMask = [.width, .height]
        button.addSubview(capsule)

        capsule.update(in: item, iconName: "antigravity", quotaRows: emptyRow, emptyStateText: "未登录",
                       light: .offline, snapshot: .empty, showStatusLights: false)
        let noAccountLength = item.length

        capsule.update(in: item, iconName: "antigravity", quotaRows: emptyRow, emptyStateText: "正在刷新",
                       light: .offline, snapshot: .empty, showStatusLights: false)
        let refreshingLength = item.length

        capsule.update(in: item, iconName: "antigravity",
                       quotaRows: [.init(prefix: "", window: "5h", remainingPercent: 80, amount: .remaining),
                                   .init(prefix: "", window: "7d", remainingPercent: 90, amount: .remaining)],
                       light: .offline, snapshot: .empty, showStatusLights: false)
        let quotaLength = item.length

        #expect(noAccountLength < refreshingLength)
        #expect(refreshingLength < quotaLength)
    }
}

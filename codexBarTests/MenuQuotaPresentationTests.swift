import AppKit
import Testing
@testable import codexAppBar

@MainActor
struct MenuQuotaPresentationTests {
    @Test func sourceCyclesInOneClickAndPersistsSeparatelyFromPanelSelection() throws {
        let domain = "tests.quota-cycle.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set(UsagePlatform.antigravity.rawValue, forKey: "viewedUsagePlatform")
        var source = MenuQuotaSource.automatic
        for next in [MenuQuotaSource.codex, .antigravity, .automatic] {
            source = source.next
            defaults.set(source.rawValue, forKey: "quotaMenuSource")
            #expect(MenuQuotaSource(rawValue: defaults.string(forKey: "quotaMenuSource") ?? "") == next)
            #expect(defaults.string(forKey: "viewedUsagePlatform") == "antigravity")
        }
        #expect(source.label(bothAvailable: true) != source.label(bothAvailable: false))
    }
    @Test func automaticAndPinnedProviderModesAreIndependentOfPanelSelection() {
        #expect(MenuQuotaSource.automatic.platforms(hasCodex: true, hasAntigravity: true) == [.codex,.antigravity])
        #expect(MenuQuotaSource.automatic.platforms(hasCodex: false, hasAntigravity: true) == [.antigravity])
        #expect(MenuQuotaSource.automatic.platforms(hasCodex: true, hasAntigravity: false) == [.codex])
        #expect(MenuQuotaSource.antigravity.platforms(hasCodex: true, hasAntigravity: false) == [.antigravity])
    }
    @Test func twoBarsReserveSpaceForMissingExtremeAndStalePercentages() {
        let samples: [Double?] = [nil, 0, 0.25, 83, 99.75, 100]
        let view = StatusQuotaBarsView(frame: .zero)
        let widths = samples.map { sample in
            view.setRows([.init(prefix: "C", window: "5h", remainingPercent: sample, amount: .remaining, isStale: true),
                          .init(prefix: "A", window: "G·7d", remainingPercent: nil, amount: .remaining)])
            return view.contentWidth
        }
        #expect(Set(widths).count == 1)
    }

    @Test func twoBarsExposeTheirValuesToAccessibility() {
        let view = StatusQuotaBarsView(frame: NSRect(x: 0, y: 0, width: 110, height: 22))
        view.setRows([.init(prefix: "C", window: "5h", remainingPercent: 38, amount: .remaining),
                      .init(prefix: "A", window: "G·7d", remainingPercent: nil, amount: .remaining)])
        #expect(view.accessibilityValue() as? String == "C 5h 38%, A G·7d —")
        view.setRows([])
        #expect(!view.isAccessibilityElement())
    }

    @Test func nativeTracksAlignAndFillFromTheReadingWhenTheModeChanges() throws {
        let view = StatusQuotaBarsView(frame: NSRect(x: 0, y: 0, width: 115, height: 24))
        let full = MenuQuotaLine(prefix: "A", window: "G·7d", remainingPercent: 100, amount: .remaining)
        let part = MenuQuotaLine(prefix: "C", window: "5h", remainingPercent: 25.5, amount: .remaining)
        view.setRows([part, full])
        view.layoutSubtreeIfNeeded()
        let fills = try #require(view.layer?.sublayers?.filter { $0.name == "quota-fill" })
        try #require(fills.count == 2)
        let trackWidth = fills[1].bounds.width
        #expect(trackWidth > 0 && abs(fills[0].bounds.width / trackWidth - 0.255) < 0.001)
        #expect(fills[0].position.x == fills[1].position.x && fills[0].position.y > fills[1].position.y)
        let color = fills[0].backgroundColor

        view.setRows([.init(prefix: "C", window: "5h", remainingPercent: 25.5, amount: .used, isStale: true),
                      .init(prefix: "A", window: "G·7d", remainingPercent: nil, amount: .used)])
        #expect(abs(fills[0].bounds.width / trackWidth - 0.745) < 0.001 && fills[0].backgroundColor == color)
        #expect(fills[0].opacity < 1 && fills[1].isHidden && fills[1].bounds.isEmpty)
        #expect(view.rows.map(\.value) == ["75%*", "—"])

        view.setRows([.init(prefix: "", window: "7d", remainingPercent: 0, amount: .remaining)])
        #expect(!fills[0].isHidden && fills[0].bounds.width == 0 && fills[1].isHidden)
        #expect(view.accessibilityValue() as? String == "7d 0%")
    }
}

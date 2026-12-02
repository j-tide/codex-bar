import AppKit
import Testing
@testable import codexAppBar

@MainActor
struct MenuQuotaPresentationTests {
    @Test func automaticAndPinnedProviderModesAreIndependentOfPanelSelection() {
        #expect(MenuQuotaSource.automatic.platforms(hasCodex: true, hasAntigravity: true) == [.codex,.antigravity])
        #expect(MenuQuotaSource.automatic.platforms(hasCodex: false, hasAntigravity: true) == [.antigravity])
        #expect(MenuQuotaSource.automatic.platforms(hasCodex: true, hasAntigravity: false) == [.codex])
        #expect(MenuQuotaSource.antigravity.platforms(hasCodex: true, hasAntigravity: false) == [.antigravity])
    }
    @Test func twoRowsReserveSpaceForEveryPercentage() {
        let widths = ["0%","100%","—","83%*"].map { value in
            PlatformQuotaLinesView.width([.init(prefix: "C", window: "5h", value: value), .init(prefix: "A", window: "G·7d", value: "—")])
        }
        #expect(Set(widths).count == 1)
    }
}

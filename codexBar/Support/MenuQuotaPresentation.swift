import AppKit
import Foundation

enum MenuQuotaSource: String, CaseIterable, Identifiable {
    case automatic, codex, antigravity
    var id: Self { self }
    var next: Self {
        switch self { case .automatic: .codex; case .codex: .antigravity; case .antigravity: .automatic }
    }

    func label(bothAvailable: Bool) -> String {
        switch self {
        case .automatic: return bothAvailable ? (L.zh ? "双平台" : "Both") : (L.zh ? "自动" : "Auto")
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        }
    }
    func platforms(hasCodex: Bool, hasAntigravity: Bool) -> [UsagePlatform] {
        switch self {
        case .codex: return [.codex]
        case .antigravity: return [.antigravity]
        case .automatic:
            if !hasAntigravity { return [.codex] }
            return hasCodex ? [.codex, .antigravity] : [.antigravity]
        }
    }
}

struct MenuQuotaLine: Equatable {
    let prefix: String
    let window: String
    let value: String
    var label: String { [prefix, window].filter { !$0.isEmpty }.joined(separator: " ") }
    var text: String { "\(label) \(value)" }
}

final class PlatformQuotaLinesView: NSView {
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .semibold)
    private var rows: [MenuQuotaLine] = []

    static func width(_ rows: [MenuQuotaLine]) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let prefix = rows.map { ($0.label as NSString).size(withAttributes: attrs).width }.max() ?? 0
        return ceil(prefix + (" 100%*" as NSString).size(withAttributes: attrs).width) + 2
    }

    func setRows(_ rows: [MenuQuotaLine]) {
        guard self.rows != rows else { return }
        self.rows = rows
        setAccessibilityElement(!rows.isEmpty)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(rows.map(\.text).joined(separator: ", "))
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: NSColor.labelColor]
        let height: CGFloat = 10
        for (index, row) in rows.enumerated() {
            let center = bounds.midY + CGFloat(rows.count - 1 - 2 * index) * height / 2
            let label = row.label as NSString
            let number = row.value as NSString
            let textHeight = number.size(withAttributes: attrs).height
            let y = center - textHeight / 2
            label.draw(at: NSPoint(x: 0, y: y), withAttributes: attrs)
            number.draw(at: NSPoint(x: bounds.width - number.size(withAttributes: attrs).width, y: y), withAttributes: attrs)
        }
    }
}

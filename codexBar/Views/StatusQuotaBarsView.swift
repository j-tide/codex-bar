import AppKit
import QuartzCore

/// Native status-item bars for the selected platform's quota windows.
final class StatusQuotaBarsView: NSView {
    private struct Metrics {
        let gap: CGFloat
        let trackHeight: CGFloat
        let rowGap: CGFloat
        let labelFont: NSFont
        let valueFont: NSFont
        let valueWidth: CGFloat

        init(gap: CGFloat, trackHeight: CGFloat, rowGap: CGFloat, labelFont: NSFont, valueFont: NSFont) {
            self.gap = gap
            self.trackHeight = trackHeight
            self.rowGap = rowGap
            self.labelFont = labelFont
            self.valueFont = valueFont
            // Reserve the column even when a reading becomes unknown or stale.
            self.valueWidth = StatusQuotaBarsView.columnWidth(["100%*", "<1%*", ">99%*"], font: valueFont)
        }
    }

    private static let single = Metrics(gap: 4, trackHeight: 5, rowGap: 0,
                                        labelFont: .monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                                        valueFont: .monospacedDigitSystemFont(ofSize: 11, weight: .regular))
    private static let dual = Metrics(gap: 3, trackHeight: 4, rowGap: 10,
                                      labelFont: .monospacedDigitSystemFont(ofSize: 8.5, weight: .medium),
                                      valueFont: .monospacedDigitSystemFont(ofSize: 9, weight: .semibold))
    private static let minTrackWidth: CGFloat = 44
    private static let standardContentWidth: CGFloat = max(
        columnWidth(["5h", "7d"], font: single.labelFont) + single.gap * 2 + minTrackWidth + single.valueWidth,
        columnWidth(["5h", "7d"], font: dual.labelFont) + dual.gap * 2 + minTrackWidth + dual.valueWidth
    )
    private static let emptyPillFont = NSFont.systemFont(ofSize: 10, weight: .medium)
    private static let emptyPillHeight: CGFloat = 15
    private static let emptyPillHorizontalPadding: CGFloat = 6
    private static let emptyPillHorizontalInset: CGFloat = 1
    private static let animationKey = "codexbar.quotaFill"
    private(set) var rows: [MenuQuotaLine] = []
    private(set) var emptyStateText: String?
    private let fills = [CALayer(), CALayer()]
    private var labelWidth: CGFloat = 0
    private var lastLayoutBounds: NSRect = .zero
    private var isEmptyPillState: Bool {
        rows.count == 1 && rows[0].label.isEmpty && rows[0].displayPercent == nil
    }
    private var resolvedEmptyStateText: String {
        emptyStateText ?? (L.zh ? "正在获取" : "Fetching…")
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for fill in fills {
            fill.name = "quota-fill"
            fill.anchorPoint = .zero
            fill.isHidden = true
            layer?.addSublayer(fill)
        }
        setAccessibilityRole(.staticText)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    private var leadingTrackOffset: CGFloat {
        labelWidth > 0 ? labelWidth + metrics.gap : 0
    }

    static func emptyPillContentWidth(for text: String, font: NSFont = emptyPillFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
            + emptyPillHorizontalPadding * 2
            + emptyPillHorizontalInset * 2
    }

    var contentWidth: CGFloat {
        guard !rows.isEmpty else { return 0 }
        if isEmptyPillState {
            return Self.emptyPillContentWidth(for: resolvedEmptyStateText)
        }
        let natural = leadingTrackOffset + Self.minTrackWidth + metrics.gap + metrics.valueWidth
        return max(Self.standardContentWidth, natural)
    }

    private var trackWidth: CGFloat {
        let available = contentWidth - leadingTrackOffset - metrics.gap - metrics.valueWidth
        return max(Self.minTrackWidth, available)
    }

    func setRows(_ newRows: [MenuQuotaLine], emptyStateText: String? = nil) {
        let visible = Array(newRows.prefix(fills.count))
        let modeLabel = visible.first?.amount.label
        if accessibilityLabel() != modeLabel { setAccessibilityLabel(modeLabel) }
        if rows == visible {
            guard isEmptyPillState, self.emptyStateText != emptyStateText else { return }
            self.emptyStateText = emptyStateText
            setAccessibilityValue(emptyStateText ?? rows.map(\.text).joined(separator: ", "))
            needsDisplay = true
            return
        }
        let previous = rows
        rows = visible
        self.emptyStateText = emptyStateText
        if previous.map(\.label) != rows.map(\.label) || previous.count != rows.count {
            labelWidth = Self.columnWidth(rows.map(\.label), font: metrics.labelFont)
        }
        setAccessibilityElement(!rows.isEmpty)
        setAccessibilityValue(isEmptyPillState
            ? (emptyStateText ?? rows.map(\.text).joined(separator: ", "))
            : rows.map(\.text).joined(separator: ", "))
        updateFills(previous: previous)
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        guard bounds != lastLayoutBounds else { return }
        lastLayoutBounds = bounds
        updateFills(previous: [])
        needsDisplay = true
    }

    private var metrics: Metrics { rows.count == 1 ? Self.single : Self.dual }

    private func track(at index: Int) -> CGRect {
        let centerY = bounds.midY + (CGFloat(rows.count - 1) / 2 - CGFloat(index)) * metrics.rowGap
        return CGRect(x: bounds.minX + leadingTrackOffset, y: centerY - metrics.trackHeight / 2,
                      width: trackWidth, height: metrics.trackHeight)
    }

    static func emptyPillRect(for text: String, font: NSFont, in bounds: CGRect) -> CGRect {
        let textWidth = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        let maxPillWidth = max(0, bounds.width - emptyPillHorizontalInset * 2)
        let pillWidth = min(maxPillWidth, textWidth + emptyPillHorizontalPadding * 2)
        return CGRect(
            x: bounds.minX + emptyPillHorizontalInset,
            y: bounds.midY - emptyPillHeight / 2,
            width: pillWidth,
            height: emptyPillHeight
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if isEmptyPillState {
            let text = resolvedEmptyStateText
            let font = Self.emptyPillFont
            let pillHeight = Self.emptyPillHeight
            let pillRect = Self.emptyPillRect(for: text, font: font, in: bounds)
            let pill = NSBezierPath(roundedRect: pillRect, xRadius: pillHeight / 2, yRadius: pillHeight / 2)
            NSColor.labelColor.withAlphaComponent(0.07).setFill()
            pill.fill()
            NSColor.labelColor.withAlphaComponent(0.16).setStroke()
            pill.lineWidth = 0.75
            pill.stroke()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.labelColor.withAlphaComponent(0.72)
            ]
            let label = text as NSString
            let size = label.size(withAttributes: attrs)
            label.draw(
                at: NSPoint(x: pillRect.midX - size.width / 2, y: pillRect.midY - size.height / 2),
                withAttributes: attrs
            )
            return
        }

        let labelAttributes: [NSAttributedString.Key: Any] = [.font: metrics.labelFont, .foregroundColor: NSColor.labelColor.withAlphaComponent(0.86)]
        for (index, row) in rows.enumerated() {
            let rect = track(at: index)
            let label = row.label as NSString
            let value = row.value as NSString
            let valueColor = row.displayPercent == nil ? NSColor.labelColor.withAlphaComponent(0.55) : NSColor.labelColor
            let valueAttributes: [NSAttributedString.Key: Any] = [.font: metrics.valueFont, .foregroundColor: valueColor]
            let size = value.size(withAttributes: valueAttributes)
            if !row.label.isEmpty {
                label.draw(at: NSPoint(x: bounds.minX, y: rect.midY - label.size(withAttributes: labelAttributes).height / 2),
                           withAttributes: labelAttributes)
            }
            let valueX = row.displayPercent == nil
                ? rect.maxX + metrics.gap + (metrics.valueWidth - size.width) / 2
                : rect.maxX + metrics.gap + metrics.valueWidth - size.width
            value.draw(at: NSPoint(x: valueX, y: rect.midY - size.height / 2),
                       withAttributes: valueAttributes)
            let trackPath = NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
            if row.displayPercent == nil {
                NSColor.labelColor.withAlphaComponent(0.13).setFill()
                trackPath.fill()
                NSColor.labelColor.withAlphaComponent(0.22).setStroke()
                trackPath.lineWidth = 0.5
                trackPath.stroke()
            } else {
                NSColor.labelColor.withAlphaComponent(0.22).setFill()
                trackPath.fill()
            }
        }
    }

    private func updateFills(previous: [MenuQuotaLine]) {
        let animate = window != nil && !isHiddenOrHasHiddenAncestor && bounds == lastLayoutBounds && !bounds.isEmpty &&
            previous.map(\.label) == rows.map(\.label) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for (i, fill) in fills.enumerated() {
            guard i < rows.count, let display = rows[i].displayPercent, let used = rows[i].usedPercent else {
                fill.removeAnimation(forKey: Self.animationKey)
                fill.isHidden = true
                fill.bounds = .zero
                continue
            }
            let rect = track(at: i)
            let pixel = 1 / (window?.backingScaleFactor ?? 1)
            let width = display > 0 ? max(pixel, rect.width * display / 100) : 0
            let from = fill.presentation()?.bounds.width ?? fill.bounds.width
            fill.isHidden = false
            fill.position = rect.origin
            fill.bounds = CGRect(x: 0, y: 0, width: width, height: rect.height)
            fill.cornerRadius = rect.height / 2
            fill.backgroundColor = CodexStatusPalette.menuBarColor(forUsedPercent: used).cgColor
            fill.opacity = rows[i].isStale ? 0.65 : 1
            if animate, previous[i].displayPercent != nil, previous[i].displayPercent != display {
                let animation = CABasicAnimation(keyPath: "bounds.size.width")
                animation.fromValue = from
                animation.toValue = width
                animation.duration = 0.38
                animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                fill.add(animation, forKey: Self.animationKey)
            } else if !animate {
                fill.removeAnimation(forKey: Self.animationKey)
            }
        }
    }

    private static func columnWidth(_ strings: [String], font: NSFont) -> CGFloat {
        ceil(strings.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0)
    }
}

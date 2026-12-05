import SwiftUI

struct AccountQuotaBar: View {
    @EnvironmentObject private var quotaDisplay: QuotaDisplaySettings
    @Environment(\.popupReduceMotion) private var reduceMotion

    let label: String?
    var groupName: String? = nil
    let usedPercent: Double?
    let resetAt: Date?
    let now: Date
    let reveal: CGFloat

    var body: some View {
        let mode = quotaDisplay.amountMode
        let displayPercent = usedPercent.map { mode.displayPercent(forUsedPercent: $0) }
        let color = usedPercent.map { CodexStatusPalette.accountQuotaColor(remainingPercent: 100 - $0) } ?? .secondary
        let reset = label.map { _ in QuotaResetPresentation(resetAt: resetAt, now: now, zh: L.zh) }
        let heading = [groupName, label, mode.label].compactMap { $0 }.joined(separator: " · ")
        let value = displayPercent.map { MetricFormat.percent.text($0) } ?? (L.zh ? "暂无读数" : "No reading")
        let shape = RoundedRectangle(cornerRadius: 5)

        HStack(spacing: 4) {
            Text(label ?? mode.label)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 0)
            if let countdown = reset?.countdown {
                HStack(spacing: 3) {
                    Image(systemName: "clock")
                    Text(countdown)
                }
                .font(.system(size: 9.5))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
            }
            Group {
                if let displayPercent { AnimatedMetric(value: displayPercent, format: .percent) }
                else { Text("—") }
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(color)
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: 35, alignment: .trailing)
        }
        .padding(.horizontal, 7)
        .frame(height: 21)
        .background {
            GeometryReader { geometry in
                Rectangle()
                    .fill(color.opacity(0.19))
                    .frame(width: geometry.size.width * (displayPercent ?? 0) / 100 * reveal)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: displayPercent)
            .background(.primary.opacity(0.04))
            .clipShape(shape)
        }
        .overlay { shape.strokeBorder(.primary.opacity(0.07), lineWidth: 0.5).allowsHitTesting(false) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(heading)
        .accessibilityValue([value, reset?.description].compactMap { $0 }.joined(separator: ", "))
        .help([heading, reset?.description].compactMap { $0 }.joined(separator: " · "))
    }
}

nonisolated struct QuotaResetPresentation {
    let countdown: String?
    let description: String

    init(resetAt: Date?, now: Date, zh: Bool, calendar: Calendar = .current) {
        guard let resetAt else {
            countdown = nil
            description = zh ? "暂无重置时间" : "No reset time reported"
            return
        }

        let time = Self.resetTime(resetAt, relativeTo: now, calendar: calendar)
        countdown = Self.remainingTime(resetAt.timeIntervalSince(now))
        if countdown == nil {
            description = zh
                ? "上次报告的配额重置时间 \(time) 已过"
                : "The last reported quota reset time (\(time)) has passed"
        } else {
            description = zh ? "\(time) 重置" : "Resets \(time)"
        }
    }

    private static func remainingTime(_ seconds: TimeInterval) -> String? {
        guard seconds > 0, seconds.isFinite else { return nil }
        let minutes = Int(seconds / 60)
        let hours = minutes / 60
        if hours >= 24 { return "\(hours / 24)d \(hours % 24)h" }
        if hours > 0 { return "\(hours)h \(minutes % 60)m" }
        return minutes > 0 ? "\(minutes)m" : "<1m"
    }

    private static func resetTime(_ date: Date, relativeTo now: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
        let time = String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        let day = String(format: "%02d/%02d", components.month ?? 1, components.day ?? 1)
        return "\(day) \(time)"
    }
}

import Foundation

struct MenuQuotaLine: Equatable {
    let prefix: String
    let window: String
    let remainingPercent: Double?
    let amount: QuotaAmountMode
    let isStale: Bool

    init(prefix: String, window: String, remainingPercent: Double?, amount: QuotaAmountMode, isStale: Bool = false) {
        self.prefix = prefix
        self.window = window
        self.remainingPercent = remainingPercent.flatMap { (0...100).contains($0) ? $0 : nil }
        self.amount = amount
        self.isStale = isStale
    }

    var usedPercent: Double? { remainingPercent.map { 100 - $0 } }
    var displayPercent: Double? { amount == .remaining ? remainingPercent : usedPercent }
    var label: String { [prefix, window].filter { !$0.isEmpty }.joined(separator: " ") }
    var percentageText: String {
        guard let number = displayPercent else { return "—" }
        if number > 0 && number < 1 { return "<1%" }
        if number > 99 && number < 100 { return ">99%" }
        return "\(Int(number.rounded()))%"
    }
    var value: String { percentageText + (isStale && displayPercent != nil ? "*" : "") }
    var text: String { [label, value].filter { !$0.isEmpty }.joined(separator: " ") }
}

extension TokenAccount {
    /// Plus 5h 窗口重置时间点文字
    var fiveHourResetDescription: String {
        guard hasFiveHourQuota else { return "" }
        return resetLabel(from: fiveHourResetAt)
    }

    /// 7d 窗口重置时间点文字
    var weeklyResetDescription: String {
        resetLabel(from: weeklyResetAt)
    }

    private func resetLabel(from date: Date?) -> String {
        guard let date = date else { return "" }
        let remaining = date.timeIntervalSinceNow
        guard remaining > 0 else { return L.zh ? "即将重置" : "Resetting soon" }

        let label = formattedResetDateTime(date)
        return L.zh ? "\(label) 重置" : "Resets \(label)"
    }

    private func formattedResetDateTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: L.zh ? "zh_CN" : "en_US_POSIX")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

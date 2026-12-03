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
    var text: String { "\(label) \(value)" }
}

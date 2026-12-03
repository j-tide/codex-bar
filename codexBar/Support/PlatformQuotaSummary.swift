import Foundation

struct PlatformQuotaSummary {
    let lines: [MenuQuotaLine]
    let details: String

    private struct Reading {
        let name: String
        let remaining: Double
    }

    static func make(platforms: [UsagePlatform], codex: TokenAccount?, desktop: AntigravityAccount?,
                     pinnedGroup: String, amount: QuotaAmountMode, sourceUnavailable: Bool,
                     desktopChecked: Date?, now: Date = Date()) -> Self {
        var lines: [MenuQuotaLine] = []
        var descriptions: [String] = []
        for platform in platforms {
            let prefix = platform == .codex ? "C" : "A"
            var readings: [Reading] = []
            var name = platform.name
            var compactGroup = ""
            var date: Date?
            var stale = false
            if platform == .codex, let codex {
                name += " · " + codex.email
                date = codex.lastChecked
                if date != nil {
                    if codex.hasFiveHourQuota, let used = codex.fiveHourUsedPercent, (0...100).contains(used) {
                        readings.append(.init(name: "5h", remaining: 100 - used))
                    }
                    if (0...100).contains(codex.weeklyUsedPercent) { readings.append(.init(name: "7d", remaining: 100 - codex.weeklyUsedPercent)) }
                }
            } else if platform == .antigravity {
                if let desktop {
                    name += " · " + desktop.email
                    if let checked = desktopChecked {
                        name += "\n\(L.zh ? "账号上次核对" : "Account last checked") \(checked.formatted(date: .abbreviated, time: .shortened))"
                    }
                    date = desktop.quota?.observedAt
                    if desktop.quota?.source == .imported { name += " · " + (L.zh ? "缓存" : "Cached") }
                    if let group = desktop.quota?.groups?.first(where: { $0.id == pinnedGroup }) {
                        name += " · " + group.displayName
                        compactGroup = group.shortName + "·"
                        readings = group.displayBuckets.compactMap { bucket in
                            bucket.remaining.map { Reading(name: bucket.windowLabel, remaining: $0) }
                        }
                    } else {
                        name += " · " + (L.zh ? "关注组无读数" : "Pinned group unavailable")
                    }
                } else { name += " · " + (L.zh ? "当前账号待核对" : "Current account unconfirmed") }
                stale = sourceUnavailable || (desktop != nil && date == nil)
            }
            if let date, now.timeIntervalSince(date) >= 600 { stale = true }
            func value(_ remaining: Double) -> String {
                let number = amount == .remaining ? remaining : 100 - remaining
                if number > 0 && number < 1 { return "<1%" }
                if number > 99 && number < 100 { return ">99%" }
                return "\(Int(number.rounded()))%"
            }
            if readings.isEmpty { lines.append(.init(prefix: prefix, window: "", value: "—")) }
            else {
                let selected: [Reading]
                if platforms.count == 1 { selected = Array(readings.prefix(2)) }
                else if let limited = readings.min(by: { $0.remaining < $1.remaining }) { selected = [limited] }
                else { selected = [] }
                lines += selected.map { .init(prefix: prefix, window: compactGroup + $0.name, value: value($0.remaining) + (stale ? "*" : "")) }
                name += "\n" + amount.label + " · " + readings.map { "\($0.name) \(value($0.remaining))" }.joined(separator: " · ")
            }
            if let date { name += "\n\(L.zh ? "采样" : "Observed") \(date.formatted(date: .abbreviated, time: .standard))" }
            if stale { name += " · " + (L.zh ? "上次读数" : "Last known reading") }
            descriptions.append(name)
        }
        return .init(lines: lines, details: descriptions.joined(separator: "\n\n"))
    }
}

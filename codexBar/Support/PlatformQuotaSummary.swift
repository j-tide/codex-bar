import Foundation

struct PlatformQuotaSummary {
    let lines: [MenuQuotaLine]
    let details: String

    private struct Reading {
        let name: String
        let remaining: Double?
    }

    static func make(platforms: [UsagePlatform], codex: TokenAccount?, desktop: AntigravityAccount?,
                     pinnedGroup: String, amount: QuotaAmountMode, sourceUnavailable: Bool,
                     desktopChecked: Date?, now: Date = Date()) -> Self {
        var lines: [MenuQuotaLine] = []
        var descriptions: [String] = []
        for platform in platforms {
            let prefix = platforms == [.codex] ? "" : String(platform.name.prefix(1))
            var readings: [Reading] = []
            var name = platform.name
            var compactGroup = ""
            var date: Date?
            var stale = false
            if platform == .codex, let codex {
                name += " · " + codex.email
                date = codex.lastChecked
                if date != nil {
                    if codex.hasFiveHourQuota, let used = codex.fiveHourUsedPercent {
                        readings.append(.init(name: "5h", remaining: 100 - used))
                    }
                    readings.append(.init(name: "7d", remaining: 100 - codex.weeklyUsedPercent))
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
                        readings = group.displayBuckets.map { bucket in
                            Reading(name: bucket.windowLabel, remaining: bucket.remaining)
                        }
                    } else {
                        name += " · " + (L.zh ? "关注组无读数" : "Pinned group unavailable")
                    }
                } else { name += " · " + (L.zh ? "当前账号待核对" : "Current account unconfirmed") }
                stale = sourceUnavailable || desktop?.quota?.source == .imported || (desktop != nil && date == nil)
            }
            if let date, !(0..<600).contains(now.timeIntervalSince(date)) { stale = true }
            let rows = readings.map {
                MenuQuotaLine(prefix: prefix, window: compactGroup + $0.name, remainingPercent: $0.remaining,
                              amount: amount, isStale: stale)
            }
            if rows.isEmpty {
                lines.append(.init(prefix: prefix, window: prefix.isEmpty ? "7d" : "", remainingPercent: nil, amount: amount))
            } else {
                if platforms.count == 1 {
                    lines.append(contentsOf: rows.prefix(2))
                } else if let limited = rows.min(by: { ($0.remainingPercent ?? .infinity) < ($1.remainingPercent ?? .infinity) }) {
                    lines.append(limited)
                }
                let values = zip(readings, rows).map { reading, row in "\(reading.name) \(row.percentageText)" }
                name += "\n" + amount.label + " · " + values.joined(separator: " · ")
            }
            if let date { name += "\n\(L.zh ? "采样" : "Observed") \(date.formatted(date: .abbreviated, time: .standard))" }
            if stale { name += " · " + (L.zh ? "上次读数" : "Last known reading") }
            descriptions.append(name)
        }
        return .init(lines: lines, details: descriptions.joined(separator: "\n\n"))
    }
}

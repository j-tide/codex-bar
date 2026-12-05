import Foundation

struct PlatformQuotaSummary {
    let lines: [MenuQuotaLine]
    let details: String

    private struct Reading {
        let name: String
        let remaining: Double?
    }

    static func make(platform: UsagePlatform, codex: TokenAccount?, desktop: AntigravityAccount?,
                     pinnedGroup: String, amount: QuotaAmountMode, sourceUnavailable: Bool,
                     desktopChecked: Date?, now: Date = Date()) -> Self {
        var prefix = ""
        var readings: [Reading] = []
        var name = platform.name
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
                let groups = (desktop.quota?.groups ?? []).filter { !$0.buckets.isEmpty }
                let pinned = groups.first { $0.id == pinnedGroup }
                let available = groups.filter { $0.buckets.contains { $0.remaining != nil } }
                if let group = available.first(where: { $0.id == pinnedGroup }) ?? available.first ?? pinned {
                    name += " · " + group.displayName
                    if group.id != pinnedGroup {
                        prefix = group.shortName
                        name += " · " + (L.zh ? "关注组无读数" : "Pinned group unavailable")
                    }
                    readings = group.displayBuckets.map { bucket in
                        Reading(name: bucket.windowLabel, remaining: bucket.remaining)
                    }
                } else {
                    name += " · " + (L.zh ? "关注组无读数" : "Pinned group unavailable")
                    readings = [.init(name: L.zh ? "额度" : "Quota", remaining: nil)]
                }
            } else { name += " · " + (L.zh ? "当前账号待核对" : "Current account unconfirmed") }
            stale = sourceUnavailable || desktop?.quota?.source == .imported || (desktop != nil && date == nil)
        }
        if let date, !(0..<600).contains(now.timeIntervalSince(date)) { stale = true }
        let rows = readings.map {
            MenuQuotaLine(prefix: prefix, window: $0.name, remainingPercent: $0.remaining,
                          amount: amount, isStale: stale)
        }
        let lines: [MenuQuotaLine]
        if rows.isEmpty {
            lines = [.init(prefix: prefix, window: platform == .codex ? "7d" : "", remainingPercent: nil, amount: amount)]
        } else {
            lines = Array(rows.prefix(2))
            let values = zip(readings, rows).map { reading, row in "\(reading.name) \(row.percentageText)" }
            name += "\n" + amount.label + " · " + values.joined(separator: " · ")
        }
        if let date { name += "\n\(L.zh ? "采样" : "Observed") \(date.formatted(date: .abbreviated, time: .standard))" }
        if stale { name += " · " + (L.zh ? "上次读数" : "Last known reading") }
        return .init(lines: lines, details: name)
    }
}

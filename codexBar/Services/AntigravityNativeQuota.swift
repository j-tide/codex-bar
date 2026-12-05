import Foundation

nonisolated struct AntigravityQuotaObservation: Sendable {
    let email: String
    let sampled: Date
    let quota: AntigravityQuota
}

nonisolated enum AntigravityQuotaReadError: LocalizedError, Equatable {
    case unavailable, mismatchedAccount, expired, needsLogin, missingCLI, timedOut

    var errorDescription: String? {
        switch self {
        case .unavailable: return L.zh ? "暂时读不到原生额度。请在 Antigravity 打开设置 → 模型，再点面板右上角的刷新按钮。" : "Open Settings → Models in Antigravity, then refresh the panel."
        case .mismatchedAccount: return L.zh ? "此读数属于另一个账号，请核对桌面登录。" : "This reading belongs to a different account. Check the desktop login."
        case .expired: return L.zh ? "额度读数已过期，请刷新。" : "The quota reading has expired. Refresh to update."
        case .needsLogin: return L.zh ? "官方 CLI 需要登录。可点面板右上角的刷新按钮，从 Antigravity 桌面读取额度。" : "The official CLI requires sign-in. Refresh the panel to read the quota from Antigravity desktop."
        case .missingCLI: return L.zh ? "未找到官方 agy。可点面板右上角的刷新按钮，从 Antigravity 桌面读取额度。" : "The official agy CLI is unavailable. Refresh the panel to read the quota from Antigravity desktop."
        case .timedOut: return L.zh ? "原生额度读取超时，保留上次读数。" : "Native quota reading timed out. The previous reading is retained."
        }
    }
}

nonisolated enum AntigravityNativeQuota {
    private struct Status: Codable {
        struct Bucket: Codable {
            let remaining_fraction: Double?
            let reset_time: String?
            let reset_in_seconds: Double?
            let disabled: Bool?
        }
        let email: String?
        let quota: [String: Bucket]?
        let plan_tier: String?
        var agent_state: String?

        var signedInIdentity: AntigravityLoginIdentity? {
            // A fresh TUI can stay on its welcome screen ("initializing") after account quotas arrive.
            guard agent_state != "authenticating", agent_state != "initializing" || quota?.isEmpty == false,
                  let email else { return nil }
            return AntigravityLoginIdentity(email)
        }
    }

    static func projectStatusLine(_ data: Data) throws -> Data {
        var status = try JSONDecoder().decode(Status.self, from: data)
        guard status.signedInIdentity != nil else { throw AntigravityQuotaReadError.unavailable }
        status.agent_state = nil
        return try JSONEncoder().encode(status)
    }

    private static func identity(_ text: String?) -> String? {
        guard let value = text?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              value.count <= 254, value.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil else { return nil }
        return value
    }

    static func statusLine(_ data: Data, sampled: Date, expected: String? = nil) throws -> AntigravityQuotaObservation {
        let report = try JSONDecoder().decode(Status.self, from: data)
        guard let email = report.signedInIdentity?.email else { throw AntigravityQuotaReadError.unavailable }
        if let expected, expected.lowercased() != email { throw AntigravityQuotaReadError.mismatchedAccount }
        var names: [String: String] = [:]
        var groups: [String: [AntigravityQuota.Bucket]] = [:]
        let quota = report.quota ?? [:]
        for key in quota.keys.sorted() {
            guard let value = quota[key], value.disabled != true else { continue }
            let parts = key.lowercased().split(separator: "-")
            guard parts.count >= 2, let suffix = parts.last else { continue }
            let window: String
            switch suffix { case "weekly", "7d": window = "weekly"; case "5h", "fivehour": window = "5h"; default: continue }
            let group = parts.dropLast().joined(separator: "-")
            let name: String
            switch group { case "gemini": name = "Gemini"; case "3p": name = "Claude / GPT"; default: name = group }
            let fraction = value.remaining_fraction.flatMap { (0...1).contains($0) ? $0 : nil }
            let relative = value.reset_in_seconds.flatMap { $0.isFinite && $0 >= 0 && $0 < 366 * 86400 ? sampled.addingTimeInterval($0) : nil }
            let reset = AntigravityQuota.parseResetDate(value.reset_time) ?? relative
            names[group] = name
            groups[group, default: []].append(.init(id: "\(group)-\(window)", window: window,
                                                   remainingFraction: fraction, resetTime: reset?.ISO8601Format()))
        }
        let sorted = groups.keys.sorted { ($0 == "gemini" ? "" : $0) < ($1 == "gemini" ? "" : $1) }
        let values = sorted.map { key in
            let buckets = groups[key, default: []].sorted { $0.window == "5h" && $1.window != "5h" }
            return AntigravityQuota.Group(displayName: names[key] ?? key, buckets: buckets)
        }
        return observation(email: email, groups: values, plan: report.plan_tier, date: sampled)
    }

    static func display(_ strings: [String], sampled: Date, expected: String? = nil,
                        verifiedDesktopAccount: String? = nil) throws -> AntigravityQuotaObservation {
        var matches = Set<String>()
        var buckets: [String: [AntigravityQuota.Bucket]] = [:]
        var group: String?
        var window: String?
        var pendingReset: Date?
        var readNextIdentity = false
        var lastBucket: (String,Int)?
        var planLabels = Set<String>()
        for raw in strings {
            let cleaned = raw.replacingOccurrences(of: #"\u001B\[[0-?]*[ -/]*[@-~]"#, with: "", options: .regularExpression)
            for row in cleaned.split(whereSeparator: \.isNewline) {
                let text = row.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.contains("\t") {
                    let columns = text.split(separator: "\t", omittingEmptySubsequences: false)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    if columns.count >= 3,
                       let rowGroup = quotaGroupKey(for: columns[0]),
                       let rowWindow = quotaWindowKey(for: columns[1]),
                       let percent = percentageValue(in: columns[2]) {
                        let reset: String? = if columns.count >= 4,
                                                let date = try? Date(columns[3], strategy: .iso8601),
                                                date.timeIntervalSince1970 > 0 {
                            date.ISO8601Format()
                        } else {
                            nil
                        }
                        upsertBucket(group: rowGroup, window: rowWindow, percent: percent, resetTime: reset,
                                     into: &buckets, lastBucket: &lastBucket)
                        group = rowGroup
                        window = nil
                        pendingReset = nil
                        continue
                    }
                }
                let lower = text.lowercased()
                if readNextIdentity { if let email = identity(text) { matches.insert(email) }; readNextIdentity = false }
                if let colon = text.firstIndex(where: { $0 == ":" || $0 == "：" }) {
                    let label = text[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    if ["account", "email", "signed in as", "账号", "账户", "邮箱"].contains(label) {
                        if let email = identity(value) { matches.insert(email) }
                        else if value.isEmpty { readNextIdentity = true }
                    } else if ["plan", "plan tier", "current plan", "subscription plan", "套餐", "当前套餐"].contains(label),
                              let plan = AntigravityPlan.resolve(rawTier: nil, name: value) {
                        planLabels.insert(plan.title)
                    }
                }
                let header = lower.trimmingCharacters(in: CharacterSet(charactersIn: ":： "))
                if let matchedGroup = quotaGroupKey(for: header) {
                    group = matchedGroup
                    window = nil
                    pendingReset = nil
                    lastBucket = nil
                    continue
                }
                guard let group else { continue }
                let remaining = lower.contains("remaining") || lower.contains("剩余")
                if let matchedWindow = quotaWindowKey(for: lower) {
                    let matchesBareHeader = (matchedWindow == "weekly" && header == "weekly")
                        || (matchedWindow == "5h" && ["5h", "five hour", "five-hour"].contains(header))
                    if remaining || matchesBareHeader {
                        window = matchedWindow
                        pendingReset = nil
                        lastBucket = nil
                    }
                }
                let reset = resetDate(in: text, relativeTo: sampled)
                if let kind = window {
                    pendingReset = reset ?? pendingReset
                    if let percent = percentageValue(in: text) {
                        upsertBucket(group: group, window: kind, percent: percent, resetTime: pendingReset?.ISO8601Format(),
                                     into: &buckets, lastBucket: &lastBucket)
                        window = nil
                        pendingReset = nil
                    }
                } else if let (key, index) = lastBucket, let reset, let bucket = buckets[key]?[index] {
                    buckets[key]?[index] = .init(id: bucket.id, window: bucket.window,
                                                remainingFraction: bucket.remainingFraction, resetTime: reset.ISO8601Format())
                }
            }
        }
        if let verified = identity(verifiedDesktopAccount) { matches.insert(verified) }
        guard matches.count == 1, let email = matches.first else {
            throw matches.isEmpty ? AntigravityQuotaReadError.unavailable : AntigravityQuotaReadError.mismatchedAccount
        }
        if let expected, expected.lowercased() != email { throw AntigravityQuotaReadError.mismatchedAccount }
        let groups = ["gemini","3p"].compactMap { key in
            buckets[key].map { AntigravityQuota.Group(displayName: key == "gemini" ? "Gemini" : "Claude / GPT", buckets: $0) }
        }
        guard groups.contains(where: { $0.buckets.contains { $0.remaining != nil } }) else { throw AntigravityQuotaReadError.unavailable }
        return observation(email: email, groups: groups, plan: planLabels.count == 1 ? planLabels.first : nil, date: sampled)
    }

    private static func quotaGroupKey(for raw: String) -> String? {
        let normalized = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ":： "))
        if ["gemini models", "gemini", "gemini 模型"].contains(normalized) { return "gemini" }
        if ["claude and gpt models", "claude & gpt models", "claude / gpt", "third-party models", "claude 和 gpt 模型", "claude 与 gpt 模型"].contains(normalized) {
            return "3p"
        }
        return nil
    }

    private static func quotaWindowKey(for raw: String) -> String? {
        let lower = raw.lowercased()
        if lower.contains("weekly") || lower.contains("7d") || lower.contains("每周") { return "weekly" }
        if lower.contains("five hour") || lower.contains("five-hour") || lower.contains("5 hour") || lower.contains("5-hour") || lower.contains("5h") || lower.contains("五小时") {
            return "5h"
        }
        return nil
    }

    private static func percentageValue(in text: String) -> Double? {
        guard let range = text.range(of: #"(?<![\d.])(?:100(?:\.0+)?|[0-9]{1,2}(?:\.[0-9]+)?)\s*%"#, options: .regularExpression) else { return nil }
        return Double(text[range].dropLast().trimmingCharacters(in: .whitespaces))
    }

    private static func upsertBucket(
        group: String,
        window: String,
        percent: Double,
        resetTime: String?,
        into buckets: inout [String: [AntigravityQuota.Bucket]],
        lastBucket: inout (String, Int)?
    ) {
        let value = AntigravityQuota.Bucket(id: group + "-" + window, window: window,
                                            remainingFraction: percent / 100, resetTime: resetTime)
        if let index = buckets[group, default: []].firstIndex(where: { $0.window == window }) {
            buckets[group]?[index] = value
            lastBucket = (group, index)
        } else {
            buckets[group, default: []].append(value)
            lastBucket = (group, buckets[group, default: []].count - 1)
        }
    }

    private static func resetDate(in text: String, relativeTo date: Date) -> Date? {
        let lower = text.lowercased()
        guard lower.contains("reset") || lower.contains("refresh in ") || lower.contains("重置") else { return nil }
        if let range = text.range(of: #"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:Z|[+-]\d{2}:\d{2})"#, options: .regularExpression) {
            return try? Date(String(text[range]), strategy: .iso8601)
        }
        guard lower.contains("in ") || lower.contains("后") else { return nil }
        var seconds = 0
        for match in lower.matches(of: /(\d+)\s*(days?|hours?|minutes?|seconds?|[dhms]|天|小时|分钟|秒)(?![a-z])/ ) {
            guard let amount = Int(match.1), amount < 32_000_000 else { return nil }
            let unit = String(match.2)
            let factor = unit.hasPrefix("d") || unit == "天" ? 86400 : unit.hasPrefix("h") || unit == "小时" ? 3600 : unit.hasPrefix("m") || unit == "分钟" ? 60 : 1
            seconds += amount * factor
        }
        return seconds > 0 && seconds < 366 * 86400 ? date.addingTimeInterval(TimeInterval(seconds)) : nil
    }

    private static func observation(email: String, groups: [AntigravityQuota.Group], plan: String?, date: Date) -> AntigravityQuotaObservation {
        return AntigravityQuotaObservation(email: email, sampled: date,
            quota: .init(groups: groups, models: nil, lastUpdated: Int64(date.timeIntervalSince1970), subscriptionTier: plan, isForbidden: nil))
    }
}

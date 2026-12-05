import Foundation

nonisolated enum CodexQuotaWindow: Int, Sendable {
    case fiveHour = 300
    case weekly = 10080

    var seconds: Int { rawValue * 60 }
}

/// Both quota feeds accept JSON numbers and numeric strings. Older numeric duration
/// fields truncate fractional values; out-of-range conversions cannot produce an Int.
nonisolated enum QuotaNumber {
    static func integer(_ value: Any?) -> Int? {
        if let integer = value as? Int { return integer }
        if let number = value as? Double { return Int(exactly: number.rounded(.towardZero)) }
        if let text = value as? String { return Int(text) }
        return nil
    }

    static func double(_ value: Any?) -> Double? {
        if let number = value as? Double { return number }
        if let integer = value as? Int { return Double(integer) }
        if let text = value as? String { return Double(text) }
        return nil
    }
}

enum WhamPayload {
    static func resetCredits(_ data: Data) throws -> WhamResetCreditsResult {
        guard let object = try? JSONSerialization.jsonObject(with: data) else {
            throw WhamError.parseError
        }

        if let json = object as? [String: Any] {
            return parseResetCredits(json)
        }
        if let array = object as? [[String: Any]] {
            return Self.resetCreditsResult(from: array)
        }

        throw WhamError.parseError
    }

    static func parseUsage(_ json: [String: Any]) throws -> WhamUsageResult {
        let planType = json["plan_type"] as? String ?? "free"
        var rateLimitResetCreditsAvailableCount: Int?
        var rateLimitResetCreditsExpiresAt: Date?

        guard let rateLimit = json["rate_limit"] as? [String: Any] else {
            throw WhamError.parseError
        }
        let windows = try Self.quotaWindows(from: rateLimit, planType: planType)
        guard let weeklyWindow = windows.weekly else { throw WhamError.parseError }

        if let resetCredits = json["rate_limit_reset_credits"] as? [String: Any] {
            rateLimitResetCreditsAvailableCount = QuotaNumber.integer(resetCredits["available_count"])
            rateLimitResetCreditsExpiresAt = Self.resetCreditsExpirationDate(from: resetCredits)
        }

        return WhamUsageResult(
            planType: planType,
            fiveHourUsedPercent: windows.fiveHour?.usedPercent,
            fiveHourResetAt: windows.fiveHour?.resetAt,
            weeklyUsedPercent: weeklyWindow.usedPercent,
            weeklyResetAt: weeklyWindow.resetAt,
            rateLimitResetCreditsAvailableCount: rateLimitResetCreditsAvailableCount,
            rateLimitResetCreditsExpiresAt: rateLimitResetCreditsExpiresAt
        )
    }

    private static func quotaWindows(
        from rateLimit: [String: Any],
        planType: String
    ) throws -> RateLimitWindows {
        let primary = try rateLimitWindow(from: rateLimit["primary_window"])
        let secondary = try rateLimitWindow(from: rateLimit["secondary_window"])
        let candidates = [primary, secondary].compactMap { $0 }

        if let exactWeekly = candidates.first(where: {
            $0.limitWindowSeconds == CodexQuotaWindow.weekly.seconds
        }) {
            let fiveHour = CodexQuotaPlan.supportsFiveHourQuota(planType)
                ? candidates.first(where: {
                    $0.limitWindowSeconds == CodexQuotaWindow.fiveHour.seconds
                })
                : nil
            return RateLimitWindows(fiveHour: fiveHour, weekly: exactWeekly)
        }

        // 兼容旧响应未携带 limit_window_seconds 的情况：旧双窗口的 secondary 是周额度；
        // 单窗口响应则只能使用唯一窗口。只要服务端提供了其他明确时长，就拒绝猜测。
        guard candidates.allSatisfy({ $0.limitWindowSeconds == nil }) else {
            return RateLimitWindows(fiveHour: nil, weekly: nil)
        }
        let weekly = secondary ?? (candidates.count == 1 ? primary : nil)
        let fiveHour = CodexQuotaPlan.supportsFiveHourQuota(planType) && secondary != nil
            ? primary
            : nil
        return RateLimitWindows(fiveHour: fiveHour, weekly: weekly)
    }

    private static func rateLimitWindow(from value: Any?) throws -> RateLimitWindow? {
        guard let json = value as? [String: Any] else { return nil }
        guard let usedPercent = QuotaNumber.double(json["used_percent"]), usedPercent.isFinite else {
            throw WhamError.parseError
        }
        let resetAt = dateValue(json["reset_at"])
        let limitWindowSeconds = QuotaNumber.integer(json["limit_window_seconds"])
        if json["limit_window_seconds"] is NSNumber, limitWindowSeconds == nil {
            throw WhamError.parseError
        }
        return RateLimitWindow(
            usedPercent: min(max(usedPercent, 0), 100),
            resetAt: resetAt,
            limitWindowSeconds: limitWindowSeconds
        )
    }

    private static func parseResetCredits(_ json: [String: Any]) -> WhamResetCreditsResult {
        let topLevel = Self.resetCreditsResult(from: json)
        if topLevel.availableCount != nil, topLevel.expiresAt != nil {
            return topLevel
        }

        let objectKeys = [
            "rate_limit_reset_credits",
            "reset_credits",
            "credits",
            "data"
        ]
        for key in objectKeys {
            if let nested = json[key] as? [String: Any] {
                return topLevel.merging(Self.resetCreditsResult(from: nested))
            }
        }

        let arrayKeys = [
            "rate_limit_reset_credits",
            "reset_credits",
            "credits",
            "items",
            "data"
        ]
        for key in arrayKeys {
            if let array = json[key] as? [[String: Any]] {
                return topLevel.merging(Self.resetCreditsResult(from: array))
            }
        }

        return topLevel
    }

    private static func resetCreditsExpirationDate(from resetCredits: [String: Any]) -> Date? {
        let absoluteKeys = [
            "expires_at",
            "expire_at",
            "expiration_at",
            "expiresAt",
            "expirationAt",
            "valid_until",
            "valid_through",
            "validUntil",
            "validThrough",
            "expires",
            "expiry",
            "expiry_at",
            "expired_at"
        ]
        for key in absoluteKeys {
            if let date = dateValue(resetCredits[key]) {
                return date
            }
        }

        let relativeKeys = [
            "expires_after_seconds",
            "expire_after_seconds",
            "seconds_until_expiration",
            "expiresAfterSeconds",
            "expireAfterSeconds",
            "secondsUntilExpiration",
            "ttl_seconds",
            "ttlSeconds"
        ]
        for key in relativeKeys {
            if let seconds = QuotaNumber.double(resetCredits[key]), seconds.isFinite, seconds > 0 {
                return Date(timeIntervalSinceNow: seconds)
            }
        }

        return nil
    }

    private static func resetCreditsResult(from resetCredits: [String: Any]) -> WhamResetCreditsResult {
        let countKeys = [
            "available_count",
            "availableCount",
            "available",
            "remaining_count",
            "remainingCount",
            "count",
            "total",
            "credits"
        ]
        let availableCount = countKeys.compactMap { QuotaNumber.integer(resetCredits[$0]) }.first
        return WhamResetCreditsResult(
            availableCount: availableCount,
            expiresAt: resetCreditsExpirationDate(from: resetCredits)
        )
    }

    private static func resetCreditsResult(from resetCredits: [[String: Any]]) -> WhamResetCreditsResult {
        let now = Date()
        let availableCredits = resetCredits.filter { credit in
            if let used = boolValue(credit["used"]), used { return false }
            if let redeemed = boolValue(credit["redeemed"]), redeemed { return false }
            if let status = credit["status"] as? String, status.lowercased() != "available" { return false }
            if let expiresAt = resetCreditsExpirationDate(from: credit), expiresAt <= now { return false }
            return true
        }
        let source = availableCredits.isEmpty ? resetCredits : availableCredits
        let expiresAt = source
            .compactMap { resetCreditsExpirationDate(from: $0) }
            .filter { $0 > now }
            .min()

        return WhamResetCreditsResult(
            availableCount: availableCredits.count,
            expiresAt: expiresAt
        )
    }

    private static func dateValue(_ value: Any?) -> Date? {
        if let date = value as? Date { return date }
        if let timeInterval = QuotaNumber.double(value), timeInterval.isFinite {
            let seconds = timeInterval > 10_000_000_000 ? timeInterval / 1000 : timeInterval
            return Date(timeIntervalSince1970: seconds)
        }
        if let string = value as? String {
            return InternetTimestamp.date(from: string)
        }
        return nil
    }

    private static func boolValue(_ value: Any?) -> Bool? {
        if let bool = value as? Bool { return bool }
        if let int = value as? Int { return int != 0 }
        if let string = value as? String {
            switch string.lowercased() {
            case "true", "1", "yes": return true
            case "false", "0", "no": return false
            default: return nil
            }
        }
        return nil
    }
}

struct WhamUsageResult {
    let planType: String
    let fiveHourUsedPercent: Double?
    let fiveHourResetAt: Date?
    let weeklyUsedPercent: Double
    let weeklyResetAt: Date?
    let rateLimitResetCreditsAvailableCount: Int?
    let rateLimitResetCreditsExpiresAt: Date?

    func merging(resetCredits: WhamResetCreditsResult?) -> WhamUsageResult {
        guard let resetCredits else { return self }
        return WhamUsageResult(
            planType: planType,
            fiveHourUsedPercent: fiveHourUsedPercent,
            fiveHourResetAt: fiveHourResetAt,
            weeklyUsedPercent: weeklyUsedPercent,
            weeklyResetAt: weeklyResetAt,
            rateLimitResetCreditsAvailableCount: resetCredits.availableCount ?? rateLimitResetCreditsAvailableCount,
            rateLimitResetCreditsExpiresAt: resetCredits.expiresAt ?? rateLimitResetCreditsExpiresAt
        )
    }
}

private struct RateLimitWindows {
    let fiveHour: RateLimitWindow?
    let weekly: RateLimitWindow?
}

private struct RateLimitWindow {
    let usedPercent: Double
    let resetAt: Date?
    let limitWindowSeconds: Int?
}

struct WhamResetCreditsResult {
    let availableCount: Int?
    let expiresAt: Date?

    func merging(_ other: WhamResetCreditsResult) -> WhamResetCreditsResult {
        WhamResetCreditsResult(
            availableCount: availableCount ?? other.availableCount,
            expiresAt: expiresAt ?? other.expiresAt
        )
    }
}

enum WhamError: LocalizedError, Equatable {
    case invalidResponse, unauthorized, deactivatedWorkspace, forbidden, parseError, superseded
    case httpError(Int)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "无效响应"
        case .unauthorized: return "授权已失效"
        case .deactivatedWorkspace: return "工作区已停用"
        case .forbidden: return "账号被封禁"
        case .parseError: return "解析失败"
        case .superseded: return "请求已被更新的授权替代"
        case .httpError(let code): return "HTTP \(code)"
        }
    }
}

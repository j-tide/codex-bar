import SwiftUI

extension AccountCard {
    static func codex(account: TokenAccount, isActive: Bool, now: Date, isRefreshing: Bool,
                      showsDetails: Bool = false, compactPool: Bool = false,
                      onActivate: @escaping () -> Void, onRefresh: @escaping () -> Void,
                      onReauth: @escaping () -> Void, onDelete: @escaping () -> Void) -> AccountCard {
        let expanded = isActive || showsDetails
        let statusColor = account.tokenExpired ? CodexStatusPalette.warning : CodexStatusPalette.color(for: account.usageStatus)
        var quotas: [AccountQuotaSection] = []
        if account.hasFiveHourQuota {
            quotas.append(.window("5h", usedPercent: account.fiveHourUsedPercent, resetAt: account.fiveHourResetAt))
        }
        quotas.append(.window("7d", usedPercent: account.weeklyUsedPercent, resetAt: account.weeklyResetAt))

        var badge: Badge?
        var notice: Notice?
        if let count = account.rateLimitResetCreditsAvailableCount, count > 0 {
            let expiration = account.upcomingCreditExpiration(at: now)
            let help = expiration.map { "\(L.resetCreditsHelp)\n\($0)" } ?? L.resetCreditsHelp
            badge = .init(text: L.resetCreditsCount(count), symbol: "gift.fill", color: CodexStatusPalette.ok,
                          help: help, accessibilityLabel: L.resetCreditsAvailable)
            if !compactPool, let expiration {
                notice = .init(text: expiration, symbol: "calendar.badge.clock",
                               color: CodexStatusPalette.brightWarning, help: L.resetCreditsExpiresAtHelp)
            }
        }

        let issue: Issue?
        if account.tokenExpired { issue = .expired }
        else if account.isBanned { issue = .suspended }
        else { issue = nil }

        return AccountCard(
            title: account.displayName, email: account.email, showsEmail: expanded, statusColor: statusColor,
            isActive: isActive, inset: expanded || compactPool, compact: compactPool,
            plan: AccountPlanBadge(planType: account.planType), now: now,
            quotas: quotas, validity: account.cardValidity(at: now),
            actions: .init(accountName: account.displayName, refreshing: isRefreshing,
                           refresh: account.isBanned ? nil : onRefresh, reauthorize: account.tokenExpired ? onReauth : nil,
                           activate: isActive || account.isBanned || account.tokenExpired ? nil : onActivate, delete: onDelete),
            issue: issue, badge: badge, notice: notice
        )
    }
}

private extension TokenAccount {
    func cardValidity(at now: Date) -> AccountCard.Validity? {
        guard planType.lowercased() != "free" else { return nil }
        guard let billing = subscriptionBilling, let date = billing.activeUntil else {
            return .init(text: L.zh ? "有效期未获取" : "Validity unavailable",
                         help: L.zh ? "尚未从订阅接口获取有效期；不会使用登录凭证里的历史日期。" : "Subscription validity has not been retrieved. Historical sign-in credential dates are not used.")
        }
        let stale = subscriptionRefreshFailed || now.timeIntervalSince(billing.checkedAt) >= 3600 || date <= now
        let label = billing.willRenew == true ? (L.zh ? "下次续订" : "Renews") : (L.zh ? "有效期至" : "Valid until")
        let dateText = date.formatted(.dateTime.month(.twoDigits).day(.twoDigits))
        return .init(text: "\(label) \(dateText)\(stale ? (L.zh ? " · 缓存" : " · Cached") : "")",
                     help: "\(label): \(date.formatted(date: .complete, time: .shortened))\n\(L.zh ? "来源：订阅接口 active_until；更新时间" : "Source: subscriptions active_until; checked"): \(billing.checkedAt.formatted(date: .abbreviated, time: .shortened))\(stale ? (L.zh ? "\n当前显示上次查询结果，等待重新验证" : "\nShowing the last result, awaiting verification") : "")")
    }

    func upcomingCreditExpiration(at now: Date) -> String? {
        guard let date = rateLimitResetCreditsExpiresAt else { return nil }
        let remaining = date.timeIntervalSince(now)
        guard remaining > 0, remaining <= 3 * 24 * 60 * 60 else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: L.zh ? "zh_CN" : "en_US_POSIX")
        formatter.dateFormat = "MM-dd HH:mm"
        return L.resetCreditsExpiresAt(formatter.string(from: date))
    }
}

extension AccountPlanBadge {
    init(planType: String) {
        let normalized = planType
            .lowercased()
            .replacingOccurrences(of: "[_\\-\\s]", with: "", options: .regularExpression)

        switch normalized {
        case "free": (title, tone) = (planType.uppercased(), .secondary)
        case "prolite", "pro5x", "codexpro5x": (title, tone) = ("PRO 5X", .proFive)
        case "pro10x", "codexpro10x": (title, tone) = ("PRO 10X", .proTen)
        case "pro25x", "codexpro25x": (title, tone) = ("PRO 25X", .proTwentyFive)
        case "pro", "promax", "pro20x", "codexpro20x": (title, tone) = ("PRO", .legacyPro)
        case "team", "business": (title, tone) = (planType.uppercased(), .teal)
        case "enterprise": (title, tone) = (planType.uppercased(), .indigo)
        case "plus": (title, tone) = (planType.uppercased(), .purple)
        default: (title, tone) = (planType.uppercased(), .gray)
        }
    }
}

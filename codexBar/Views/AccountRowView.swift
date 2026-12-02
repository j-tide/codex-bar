import SwiftUI

struct AccountPlanBadge {
    enum Tone: Hashable {
        case secondary, proFive, proTen, proTwentyFive, legacyPro, teal, indigo, purple, gray

        var color: Color {
            switch self {
            case .secondary: return .secondary
            case .proFive: return .blue
            case .proTen: return .indigo
            case .proTwentyFive, .legacyPro: return CodexStatusPalette.warning
            case .teal: return .teal
            case .indigo: return .indigo
            case .purple: return .purple
            case .gray: return .gray
            }
        }
    }

    let title: String
    let tone: Tone

    init(antigravity plan: AntigravityPlan) {
        title = plan.title
        switch plan {
        case .ultra20x, .ultra: tone = .purple
        case .ultra5x: tone = .indigo
        case .pro, .plus: tone = .teal
        case .free, .other: tone = .secondary
        }
    }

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

/// Small account pools show full quotas; larger pools keep backups compact.
struct AccountRowView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.popupLiveUpdates) private var liveUpdates
    @State private var quotaRevealed = false
    private var quotaReveal: CGFloat { quotaRevealed || reduceMotion || !liveUpdates ? 1 : 0 }
    @EnvironmentObject var language: LanguageSettings

    let account: TokenAccount
    let isActive: Bool
    let now: Date
    let isRefreshing: Bool
    var showsDetails = false
    var compactPool = false
    private var expanded: Bool { isActive || showsDetails }
    let onActivate: () -> Void
    let onRefresh: () -> Void
    let onReauth: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let _ = language.identity
        let planBadge = AccountPlanBadge(planType: account.planType)
        let fiveHourUsedPercent = account.hasFiveHourQuota
            ? account.fiveHourUsedPercent
            : nil
        let fiveHourResetDescription = account.fiveHourResetDescription
        let weeklyResetDescription = account.weeklyResetDescription
        let showWeeklyReset = !weeklyResetDescription.isEmpty

        AccountCard(title: displayName, email: expanded ? account.email : nil, statusColor: statusColor,
                    isActive: isActive, inset: expanded || compactPool, compact: compactPool, plan: planBadge) {
            if hasResetCredits { resetCreditsBadge }
        } actions: {
            AccountCardActions(accountName: displayName, compact: compactPool, refreshing: isRefreshing,
                               refresh: account.isBanned ? nil : onRefresh,
                               reauthorize: account.tokenExpired ? onReauth : nil,
                               activate: isActive || account.isBanned || account.tokenExpired ? nil : onActivate,
                               delete: onDelete)
        } metadata: {
            subscriptionValidity
        } details: {
            if shouldShowResetCreditsExpiration && !compactPool {
                resetCreditsExpirationInfo
            }

            // Line 2: usage info
            if account.tokenExpired {
                HStack(spacing: PopupSpacing.compact) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.orange)
                    Text(L.tokenExpiredHint)
                        .font(.system(size: 10))
                        .foregroundColor(.orange)
                    Spacer()
                }
            } else if account.isBanned {
                HStack(spacing: PopupSpacing.compact) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.red)
                    Text(L.accountSuspended)
                        .font(.system(size: 10))
                        .foregroundColor(.red)
                    Spacer()
                }
            } else {
                if let fiveHourUsedPercent {
                    HStack(alignment: .top, spacing: PopupSpacing.regular) {
                        AccountQuotaColumn(
                            label: "5h",
                            usedPercent: fiveHourUsedPercent,
                            resetDescription: fiveHourResetDescription,
                            showReset: !compactPool && !fiveHourResetDescription.isEmpty,
                            reveal: quotaReveal
                        )
                        AccountQuotaColumn(
                            label: "7d",
                            usedPercent: account.weeklyUsedPercent,
                            resetDescription: weeklyResetDescription,
                            showReset: !compactPool && showWeeklyReset,
                            reveal: quotaReveal
                        )
                    }
                } else {
                    AccountQuotaColumn(
                        label: "7d",
                        usedPercent: account.weeklyUsedPercent,
                        resetDescription: weeklyResetDescription,
                        showReset: !compactPool && showWeeklyReset,
                        reveal: quotaReveal
                    )
                }
            }
        }
        .task {
            guard liveUpdates, !reduceMotion else { return }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.7)) { quotaRevealed = true }
        }
        .onDisappear { quotaRevealed = false }
        .help(account.email)
    }

    @ViewBuilder
    private var subscriptionValidity: some View {
        if account.planType.lowercased() != "free" {
            if let billing = account.subscriptionBilling, let date = billing.activeUntil {
                let stale = account.subscriptionRefreshFailed || now.timeIntervalSince(billing.checkedAt) >= 3600 || date <= now
                let label = billing.willRenew == true
                    ? (L.zh ? "下次续订" : "Renews")
                    : (L.zh ? "有效期至" : "Valid until")
                let dateText = date.formatted(.dateTime.month(.twoDigits).day(.twoDigits))
                Text("\(label) \(dateText)\(stale ? (L.zh ? " · 缓存" : " · Cached") : "")")
                    .font(.system(size: 9)).foregroundStyle(.secondary).fixedSize()
                    .help("\(label): \(date.formatted(date: .complete, time: .shortened))\n\(L.zh ? "来源：订阅接口 active_until；更新时间" : "Source: subscriptions active_until; checked"): \(billing.checkedAt.formatted(date: .abbreviated, time: .shortened))\(stale ? (L.zh ? "\n当前显示上次查询结果，等待重新验证" : "\nShowing the last result, awaiting verification") : "")")
            } else {
                Text(L.zh ? "有效期未获取" : "Validity unavailable")
                    .font(.system(size: 9)).foregroundStyle(.secondary).fixedSize()
                    .help(L.zh ? "尚未从订阅接口获取有效期；不会使用登录凭证里的历史日期。" : "Subscription validity has not been retrieved. Historical sign-in credential dates are not used.")
            }
        }
    }

    private var displayName: String {
        account.displayName
    }

    private var statusColor: Color {
        if account.tokenExpired { return CodexStatusPalette.warning }
        return CodexStatusPalette.color(for: account.usageStatus)
    }

    private var resetCreditsBadge: some View {
        AccountCardBadge(color: resetCreditsColor) {
            Image(systemName: "gift.fill")
            Text(resetCreditsText)
        }
        .help(shouldShowResetCreditsExpiration ? "\(L.resetCreditsHelp)\n\(resetCreditsExpirationText)" : L.resetCreditsHelp)
        .accessibilityLabel(L.resetCreditsAvailable)
        .accessibilityValue(resetCreditsText)
    }

    private var resetCreditsText: String {
        guard let count = account.rateLimitResetCreditsAvailableCount else { return L.resetCreditsUnknown }
        return L.resetCreditsCount(count)
    }

    private var hasResetCredits: Bool {
        guard let count = account.rateLimitResetCreditsAvailableCount else { return false }
        return count > 0
    }

    private var resetCreditsColor: Color {
        guard let count = account.rateLimitResetCreditsAvailableCount, count > 0 else {
            return .secondary
        }
        return CodexStatusPalette.ok
    }

    private var shouldShowResetCreditsExpiration: Bool {
        guard let count = account.rateLimitResetCreditsAvailableCount,
              count > 0,
              let expiresAt = account.rateLimitResetCreditsExpiresAt else {
            return false
        }
        return isWithinResetCreditsReminderWindow(expiresAt)
    }

    private var resetCreditsExpirationInfo: some View {
        HStack(spacing: PopupSpacing.compact) {
            Image(systemName: resetCreditsExpirationIcon)
                .font(.system(size: 10, weight: .semibold))
            Text(resetCreditsExpirationText)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: PopupSpacing.compact)
        }
        .foregroundColor(resetCreditsExpirationColor)
        .padding(.horizontal, PopupSpacing.regular)
        .padding(.vertical, PopupSpacing.compact)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(resetCreditsExpirationColor.opacity(0.2))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(resetCreditsExpirationColor.opacity(0.42), lineWidth: 1)
        )
        .help(L.resetCreditsExpiresAtHelp)
    }

    private func isWithinResetCreditsReminderWindow(_ expiresAt: Date) -> Bool {
        let remaining = expiresAt.timeIntervalSince(now)
        return remaining > 0 && remaining <= 3 * 24 * 60 * 60
    }

    private var resetCreditsExpirationColor: Color {
        CodexStatusPalette.brightWarning
    }

    private var resetCreditsExpirationIcon: String {
        "calendar.badge.clock"
    }

    private var resetCreditsExpirationText: String {
        guard let expiresAt = account.rateLimitResetCreditsExpiresAt else { return "" }
        return L.resetCreditsExpiresAt(formattedResetCreditsExpirationDate(expiresAt))
    }

    private func formattedResetCreditsExpirationDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: L.zh ? "zh_CN" : "en_US_POSIX")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

}

struct AccountCard<Badges: View, Actions: View, Metadata: View, Details: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title: String
    let email: String?
    let statusColor: Color
    let isActive: Bool
    let inset: Bool
    let compact: Bool
    var inspected: Bool? = nil
    var inspectionLabel: String? = nil
    var plan: AccountPlanBadge?
    var onSelect: (() -> Void)? = nil
    @ViewBuilder var badges: () -> Badges
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var metadata: () -> Metadata
    @ViewBuilder var details: () -> Details

    private var highlighted: Bool { inspected ?? isActive }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: PopupSpacing.compact) {
                Circle().fill(statusColor).frame(width: 7, height: 7)
                selectable { titleLabel }
                if let plan {
                    AccountCardBadge(color: plan.tone.color) { Text(plan.title) }
                }
                badges()
                if isActive {
                    AccountCardBadge(color: PopupLayout.accent) {
                        Image(systemName: "checkmark.circle.fill")
                        Text(L.zh ? "当前账号" : "Current")
                    }
                }
                if inspected == true && !isActive {
                    AccountCardBadge(color: PopupLayout.accent) {
                        Image(systemName: "checkmark")
                        Text(inspectionLabel ?? (L.zh ? "已选中" : "Selected"))
                    }
                }
                Spacer(minLength: PopupSpacing.compact)
                actions()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let email {
                HStack(spacing: 8) {
                    selectable {
                        Text(email).font(.system(size: 11)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle).help(email)
                    }
                    Spacer(minLength: 0)
                    metadata()
                }
            } else {
                metadata()
            }
            details()
        }
        .padding(.vertical, PopupSpacing.regular)
        .padding(.horizontal, inset ? 10 : 0)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(highlighted ? PopupLayout.accent.opacity(0.09) : Color.primary.opacity(compact ? 0.025 : 0))
        )
        .overlay(alignment: .leading) {
            if highlighted {
                Capsule().fill(Color.accentColor).frame(width: 3).padding(.vertical, 7)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: highlighted)
        .accessibilityAddTraits(highlighted ? .isSelected : [])
    }

    @ViewBuilder private func selectable<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if let onSelect {
            Button(action: onSelect, label: content).buttonStyle(.plain)
        } else {
            content()
        }
    }

    private var titleLabel: some View {
        Text(title)
            .font(.system(size: 13, weight: highlighted ? .semibold : .medium))
            .foregroundColor(.primary)
            .lineLimit(1).truncationMode(.middle)
            .help(title)
    }
}

struct AccountCardActions: View {
    let accountName: String
    let compact: Bool
    let refreshing: Bool
    let refresh: (() -> Void)?
    var refreshLabel: String = L.refreshUsage
    var reauthorize: (() -> Void)? = nil
    let activate: (() -> Void)?
    var secondaryActivationTitle: String? = nil
    var removeFromList = false
    let delete: () -> Void

    private var deleteTitle: String {
        removeFromList ? (L.zh ? "从本机列表移除" : "Remove from this list") : L.delete
    }

    private var deletePrompt: String {
        removeFromList
            ? (L.zh ? "从本机列表移除 \(accountName)？" : "Remove \(accountName) from this list?")
            : L.confirmDelete(accountName)
    }

    private func confirmDelete() {
        let alert = NSAlert()
        alert.messageText = deletePrompt
        alert.alertStyle = .warning
        alert.addButton(withTitle: deleteTitle)
        alert.addButton(withTitle: L.cancel)
        if PopupModalPresenter.run({ alert.runModal() }) == .alertFirstButtonReturn { delete() }
    }

    var body: some View {
        if compact {
            Menu {
                if let secondaryActivationTitle, let activate { Button(secondaryActivationTitle, action: activate) }
                Button(refreshLabel) { refresh?() }.disabled(refreshing || refresh == nil)
                if let reauthorize { Button(L.reauth, action: reauthorize) }
                Divider()
                Button(deleteTitle, role: .destructive, action: confirmDelete)
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
                    .frame(width: 20, height: 22)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .focusable(false).focusEffectDisabled()
            .help(L.zh ? "账号操作" : "Account actions")
            .accessibilityLabel("\(accountName) · \(L.zh ? "账号操作" : "Account actions")")
        } else {
            Button(action: confirmDelete) { Image(systemName: "trash").font(.system(size: 10)) }
                .buttonStyle(.borderless).focusable(false).foregroundStyle(.secondary)
                .help(deleteTitle).accessibilityLabel(deletePrompt)
            if let refresh, reauthorize == nil {
                Button(action: refresh) {
                    RefreshIconView(isRefreshing: refreshing, size: 14, fontSize: 10, weight: .medium)
                }
                .buttonStyle(.borderless).focusable(false).foregroundStyle(.secondary)
                .disabled(refreshing).help(refreshLabel).accessibilityLabel(refreshLabel)
            }
        }
        if let reauthorize {
            Button(L.reauth, action: reauthorize)
                .font(.system(size: 10, weight: .medium)).popupGlassButton(tint: .orange, compact: true)
        } else if let activate, !compact || secondaryActivationTitle == nil {
            Button(secondaryActivationTitle ?? L.switchBtn, action: activate)
                .font(.system(size: 11)).popupGlassButton(tint: PopupLayout.accent, compact: true)
        }
    }
}

struct AccountCardBadge<Content: View>: View {
    let color: Color
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 3, content: content)
            .font(.system(size: 9, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .frame(height: 18)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(color.opacity(0.18), lineWidth: 0.5) }
            .fixedSize()
    }
}

struct AccountQuotaColumn: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var quotaDisplay: QuotaDisplaySettings
    var label: String? = nil
    let usedPercent: Double?
    let resetDescription: String
    let showReset: Bool
    var reveal: CGFloat = 1

    var body: some View {
        let displayPercent = usedPercent.map { quotaDisplay.amountMode.displayPercent(forUsedPercent: $0) }
        let usageColor = usedPercent.map { CodexStatusPalette.color(forUsedPercent: $0) } ?? .secondary
        let heading = label.map { "\(quotaDisplay.amountMode.shortLabel) \($0)" } ?? quotaDisplay.amountMode.label
        VStack(alignment: .leading, spacing: PopupSpacing.compact) {
            HStack(spacing: PopupSpacing.compact) {
                Text(heading)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Spacer()
                Group {
                    if let displayPercent { AnimatedMetric(value: displayPercent, format: .percent) }
                    else { Text("—") }
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(usageColor)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.10))
                    if let displayPercent {
                        Capsule().fill(usageColor)
                            .frame(width: geometry.size.width * displayPercent / 100 * reveal)
                    }
                }
            }
            .frame(height: 5)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: displayPercent)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(heading)
            .accessibilityValue(displayPercent.map { "\(Int($0))%" } ?? (L.zh ? "暂无读数" : "No reading"))

            if showReset {
                Text(label.map { "\($0): \(resetDescription)" } ?? resetDescription)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .help(resetDescription.isEmpty ? heading : "\(heading): \(resetDescription)")
    }
}

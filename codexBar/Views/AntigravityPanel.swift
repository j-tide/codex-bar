import AppKit
import SwiftUI

struct AntigravityPanel: View {
    @ObservedObject var store: AntigravityStore
    var now = Date()
    var visibleRefreshInterval: TimeInterval = 30
    var pendingAddConfirmation: Binding<Bool> = .constant(false)
    var pendingJSONImport: Binding<Bool> = .constant(false)
    var expandedAccountID: Binding<String?>? = nil
    var onReauth: (AntigravityAccount) -> Void = { _ in }
    var onImportJSONText: (String) -> String? = { _ in nil }
    @State private var localExpandedID: String?
    private var expandedID: String? {
        get { expandedAccountID?.wrappedValue ?? localExpandedID }
        nonmutating set {
            localExpandedID = newValue
            expandedAccountID?.wrappedValue = newValue
        }
    }
    @State private var authorizationCode = ""
    @State private var pendingSwitchAccount: AntigravityAccount?
    @State private var importJSONText = ""
    @State private var importJSONError: String?
    @AppStorage("antigravity.pinnedGroup") private var pinnedGroup = "gemini"
    @EnvironmentObject private var quotaDisplay: QuotaDisplaySettings
    @Environment(\.popupLiveUpdates) private var liveUpdates
    @Environment(\.popupReduceMotion) private var reduceMotion
    @Environment(\.popupIsVisible) private var popupIsVisible

    private var hasInlineCard: Bool {
        store.login.intent != nil
            || pendingAddConfirmation.wrappedValue
            || pendingJSONImport.wrappedValue
            || pendingSwitchAccount != nil
            || store.problem != nil
    }

    var body: some View {
        // An incoming quota can be newer than the menu's minute tick.
        let displayDate = liveUpdates ? Date() : now
        let allRows = store.orderedAccounts.map { account in
            (account: account, status: account.quota?.availability ?? .unread,
             isCached: account.quota?.isCached(at: displayDate) ?? false)
        }
        PopupSection(title: L.zh ? "Antigravity 额度" : "Antigravity quota", spacing: 8) {
            Spacer()
            AccountAvailabilitySummary(states: allRows.map(\.status), cachedCount: allRows.filter(\.isCached).count)
        } content: {
            if store.accounts.isEmpty && !hasInlineCard {
                AccountEmptyState(hint: L.zh ? "点击下方添加或导入 Google 账号" : "Add or import a Google account below")
            } else {
                let useCompactBackups = store.accounts.count >= 3
                VStack(alignment: .leading, spacing: 7) {
                    inlineStatusCards
                    let current = store.currentAccount
                    let backups = store.backupAccounts
                    if hasInlineCard {
                        if current != nil || !backups.isEmpty {
                            ScrollView(.vertical) {
                                VStack(spacing: useCompactBackups ? 6 : 7) {
                                    if let current {
                                        accountRow(current,
                                                   status: current.quota?.availability ?? .unread,
                                                   isCached: current.quota?.isCached(at: displayDate) ?? false,
                                                   at: displayDate)
                                    }
                                    ForEach(backups) { account in
                                        accountRow(account,
                                                   status: account.quota?.availability ?? .unread,
                                                   isCached: account.quota?.isCached(at: displayDate) ?? false,
                                                   at: displayDate)
                                    }
                                }
                            }
                            .scrollIndicators(.automatic)
                            .scrollBounceBehavior(.basedOnSize)
                            .frame(maxHeight: .infinity)
                        }
                    } else {
                        if let current {
                            if backups.isEmpty {
                                ScrollView(.vertical) {
                                    accountRow(current,
                                               status: current.quota?.availability ?? .unread,
                                               isCached: current.quota?.isCached(at: displayDate) ?? false,
                                               at: displayDate)
                                }
                                .scrollIndicators(.hidden)
                                .scrollBounceBehavior(.basedOnSize)
                                .frame(maxHeight: .infinity)
                            } else {
                                accountRow(current,
                                           status: current.quota?.availability ?? .unread,
                                           isCached: current.quota?.isCached(at: displayDate) ?? false,
                                           at: displayDate)
                            }
                        }
                        if !backups.isEmpty {
                            AccountPoolScrollView(accountCount: backups.count, showFooter: false) {
                                LazyVStack(spacing: useCompactBackups ? 6 : 7) {
                                    ForEach(backups) { account in
                                        accountRow(account,
                                                   status: account.quota?.availability ?? .unread,
                                                   isCached: account.quota?.isCached(at: displayDate) ?? false,
                                                   at: displayDate)
                                    }
                                }
                            }
                            .frame(maxHeight: .infinity)
                        }
                    }
                    if let issue = store.quotaProblem {
                        Text(issue)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .help(issue)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: hasInlineCard)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: expandedID)
            }
        }
        .frame(width: PopupLayout.columnWidth)
        .task(id: popupIsVisible) {
            guard liveUpdates, popupIsVisible else { return }
            let needsDiscovery = store.accounts.isEmpty
            let hasUnread = store.accounts.contains { $0.quota == nil }
            await store.refresh(
                force: false,
                discoverIfEmpty: needsDiscovery,
                minimumInterval: (needsDiscovery || hasUnread) ? 30 : visibleRefreshInterval
            )
        }
        .onChange(of: store.login) { previous, stage in
            if stage != .idle {
                pendingAddConfirmation.wrappedValue = false
                pendingJSONImport.wrappedValue = false
                pendingSwitchAccount = nil
            }
            if case .waiting(_, let step) = stage,
               step == .authorizationCode || step == .browser || step == .needsDesktop {
            } else {
                authorizationCode = ""
            }
            if case .activate(let target) = previous.intent, stage == .idle, store.currentAccount?.identity == target {
                expandedID = nil
            }
        }
        .onChange(of: pendingAddConfirmation.wrappedValue) { _, isPending in
            if isPending {
                pendingSwitchAccount = nil
                pendingJSONImport.wrappedValue = false
            }
        }
        .onChange(of: pendingJSONImport.wrappedValue) { _, isImporting in
            if isImporting {
                pendingSwitchAccount = nil
                pendingAddConfirmation.wrappedValue = false
                importJSONError = nil
            } else {
                importJSONText = ""
                importJSONError = nil
            }
        }
        .onChange(of: popupIsVisible) { _, visible in
            guard !visible else { return }
            resetTransientState()
        }
        .onDisappear {
            resetTransientState()
        }
    }

    private func resetTransientState() {
        authorizationCode = ""
        expandedID = nil
        pendingSwitchAccount = nil
        pendingAddConfirmation.wrappedValue = false
        pendingJSONImport.wrappedValue = false
        importJSONText = ""
        importJSONError = nil
    }

    private func accountRow(_ account: AntigravityAccount, status: AccountQuotaAvailability, isCached: Bool, at date: Date) -> some View {
        let isCurrent = store.currentAccount?.identity == account.identity
        let isExpired = store.isTokenExpired(for: account.identity)
        let hasCreds = store.hasCredentials(for: account.identity)
        let canCloudRefresh = hasCreds && store.hasOAuthConfiguration
        let canRefresh = canCloudRefresh || isCurrent
        let needsReauth = store.hasOAuthConfiguration && (isExpired || (!hasCreds && !isCurrent))
        let isRowRefreshing = store.refreshingAccounts.contains(account.id) || (isCurrent && store.refreshing)
        let color: Color = if isExpired {
            CodexStatusPalette.warning
        } else {
            switch status {
            case .available: CodexStatusPalette.ok
            case .unavailable: CodexStatusPalette.unavailable
            case .partial, .unread: .secondary
            }
        }
        let plan = account.displayPlan.map { AccountPlanBadge(antigravity: $0) }
        let compact = store.accounts.count >= 3
        let expanded = expandedID == account.id
        if !isCurrent && compact && !expanded {
            return AnyView(
                compactBackupRow(account, plan: plan, color: color, status: status,
                                 isExpired: isExpired, canRefresh: canRefresh, needsReauth: needsReauth,
                                 isRowRefreshing: isRowRefreshing, at: date)
            )
        }
        return AnyView(AccountCard(title: account.displayName, email: account.email, statusColor: color, isActive: isCurrent,
                           inset: true, compact: compact, plan: plan,
                           hasQuotaReadings: !isExpired && account.quota?.hasReadings == true,
                           onToggleDetails: {
                               expandedID = expandedID == account.id ? nil : account.id
                           }) {
            EmptyView()
        } actions: {
            AccountCardActions(accountName: account.email, compact: compact, refreshing: isRowRefreshing,
                               refresh: (!isExpired && canRefresh) ? {
                                   Task { await store.refreshAccount(account.identity) }
                               } : nil,
                               refreshLabel: L.refreshUsage,
                               reauthorize: needsReauth ? { onReauth(account) } : nil,
                               activate: isCurrent ? nil : {
                                   pendingAddConfirmation.wrappedValue = false
                                   pendingJSONImport.wrappedValue = false
                                   pendingSwitchAccount = account
                               },
                               removeFromList: true,
                               delete: { store.forget(account.identity) })
                .disabled(store.login != .idle)
        } metadata: {
            Group {
                if status == .unread {
                    Text(L.zh ? "待读取" : "Not yet read")
                } else if let sample = account.quota?.observedAt {
                    let timeText = Self.formatSampleTime(sample, relativeTo: date)
                    let text = isCached
                        ? "\(quotaDisplay.amountMode.shortLabel) · \(L.zh ? "缓存" : "Cached") \(timeText)"
                        : "\(quotaDisplay.amountMode.shortLabel) · \(timeText)"
                    Text(text)
                        .monospacedDigit()
                        .help(sample.formatted(date: .abbreviated, time: .standard))
                } else {
                    Text("\(quotaDisplay.amountMode.shortLabel) · \(L.zh ? "缓存" : "Cached")")
                }
            }
            .font(.system(size: 9.5)).foregroundStyle(.secondary).fixedSize()
        } details: { quotaReveal in
            if isExpired {
                HStack(spacing: PopupSpacing.compact) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.orange)
                    Text(L.tokenExpiredHint)
                        .font(.system(size: 10))
                        .foregroundColor(.orange)
                    Spacer()
                }
            } else {
                quotaDetail(account, expanded: expanded, at: date, reveal: quotaReveal)
            }
        }
        .help(account.email))
    }

    struct CompactGroupSummary: Equatable {
        let label: String
        let percentText: String
        let usedPercent: Double?
    }

    static func compactGroupInitial(for group: AntigravityQuota.Group) -> String {
        switch group.id {
        case "gemini": return "G"
        case "3p": return "C"
        default: return group.shortName
        }
    }

    static func compactGroupSummary(for group: AntigravityQuota.Group, amountMode: QuotaAmountMode) -> CompactGroupSummary {
        let label = compactGroupInitial(for: group)
        guard let minRemaining = group.buckets.compactMap(\.remaining).min() else {
            return CompactGroupSummary(label: label, percentText: "—", usedPercent: nil)
        }
        let usedPercent = 100 - minRemaining
        let displayed = Int(amountMode.displayPercent(forUsedPercent: usedPercent).rounded())
        return CompactGroupSummary(label: label, percentText: "\(displayed)%", usedPercent: usedPercent)
    }

    private func compactBackupRow(_ account: AntigravityAccount, plan: AccountPlanBadge?, color: Color,
                                  status: AccountQuotaAvailability, isExpired: Bool,
                                  canRefresh: Bool, needsReauth: Bool, isRowRefreshing: Bool,
                                  at date: Date) -> some View {
        HStack(spacing: 6) {
            Button {
                expandedID = account.id
            } label: {
                HStack(spacing: 5) {
                    Circle().fill(color).frame(width: 7, height: 7)
                    Text(account.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let plan {
                        AccountCardBadge(color: plan.tone.color) { Text(plan.title) }
                    }
                    Spacer(minLength: 4)
                    compactQuotaSummary(account, status: status, isExpired: isExpired)
                        .fixedSize()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)

            AccountCardActions(accountName: account.email, compact: true, refreshing: isRowRefreshing,
                               refresh: (!isExpired && canRefresh) ? {
                                   Task { await store.refreshAccount(account.identity) }
                               } : nil,
                               refreshLabel: L.refreshUsage,
                               reauthorize: needsReauth ? { onReauth(account) } : nil,
                               activate: {
                                   pendingAddConfirmation.wrappedValue = false
                                   pendingJSONImport.wrappedValue = false
                                   pendingSwitchAccount = account
                               },
                               removeFromList: true,
                               delete: { store.forget(account.identity) })
                .disabled(store.login != .idle)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
        }
        .help(compactHelpText(account: account, status: status, isExpired: isExpired, at: date))
    }

    @ViewBuilder
    private func compactQuotaSummary(_ account: AntigravityAccount, status: AccountQuotaAvailability, isExpired: Bool) -> some View {
        if isExpired {
            HStack(spacing: 3) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 9))
                Text(L.zh ? "已过期" : "Expired")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(CodexStatusPalette.warning)
        } else if status == .unread {
            Text(L.zh ? "待读取" : "Unread")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        } else {
            switch account.quota?.displayRows ?? .empty {
            case .groups(let groups):
                HStack(spacing: 6) {
                    ForEach(Array(groups.prefix(2))) { group in
                        let summary = Self.compactGroupSummary(for: group, amountMode: quotaDisplay.amountMode)
                        HStack(spacing: 2) {
                            Text(summary.label)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            Text(summary.percentText)
                                .font(.system(size: 10, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(summary.usedPercent.map { CodexStatusPalette.color(forUsedPercent: $0) } ?? .secondary)
                        }
                    }
                }
            case .models(let models):
                if let minRemaining = models.compactMap(\.remaining).min() {
                    let used = 100 - minRemaining
                    let displayed = Int(quotaDisplay.amountMode.displayPercent(forUsedPercent: used).rounded())
                    Text("\(displayed)%")
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(CodexStatusPalette.color(forUsedPercent: used))
                } else {
                    Text("—").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            case .empty:
                Text("—").font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }

    private func compactHelpText(account: AntigravityAccount, status: AccountQuotaAvailability, isExpired: Bool, at date: Date) -> String {
        var lines = [account.email]
        if isExpired {
            lines.append(L.tokenExpiredHint)
        } else if status == .unread {
            lines.append(L.zh ? "待读取" : "Not yet read")
        } else if case .groups(let groups) = account.quota?.displayRows ?? .empty {
            let groupLines = groups.map { group in
                let parts = group.displayBuckets.map { bucket -> String in
                    if let remaining = bucket.remaining {
                        let displayed = Int(quotaDisplay.amountMode.displayPercent(forUsedPercent: 100 - remaining).rounded())
                        return "\(bucket.windowLabel) \(displayed)%"
                    }
                    return "\(bucket.windowLabel) —"
                }
                return "\(group.displayName): \(parts.joined(separator: " · "))"
            }
            lines.append(contentsOf: groupLines)
        }
        if let sample = account.quota?.observedAt {
            lines.append("\(L.zh ? "更新时间" : "Updated"): \(Self.formatSampleTime(sample, relativeTo: date))")
        }
        lines.append(L.zh ? "点击展开完整额度" : "Click to expand full quota")
        return lines.joined(separator: "\n")
    }

    private static func formatSampleTime(_ sample: Date, relativeTo date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: sample)
        let timeText = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        if calendar.isDate(sample, inSameDayAs: date) {
            return timeText
        }
        return String(format: "%02d/%02d %@", parts.month ?? 1, parts.day ?? 1, timeText)
    }

    @ViewBuilder private func quotaDetail(_ account: AntigravityAccount, expanded: Bool, at date: Date, reveal: CGFloat) -> some View {
        switch account.quota?.displayRows ?? .empty {
        case .groups(let groups):
            VStack(alignment: .leading, spacing: expanded ? 6 : 5) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    if expanded && index > 0 {
                        Rectangle()
                            .fill(Color.primary.opacity(0.07))
                            .frame(height: 0.5)
                    }
                    quotaGroup(group, expanded: expanded, at: date, reveal: reveal)
                }
            }
        case .models(let models):
            VStack(alignment: .leading, spacing: PopupSpacing.compact) {
                ForEach(models) { model in
                    quotaColumn(model.name, remaining: model.remaining, includeModePrefix: false, at: date, reveal: reveal)
                }
            }
        case .empty:
            quotaColumn(nil, remaining: nil, at: date, reveal: reveal)
        }
    }

    @ViewBuilder
    private func quotaGroup(_ group: AntigravityQuota.Group, expanded: Bool, at date: Date, reveal: CGFloat) -> some View {
        if expanded {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: PopupSpacing.compact) {
                    Text(group.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Button { pinnedGroup = group.id } label: {
                        Image(systemName: pinnedGroup == group.id ? "pin.fill" : "pin")
                            .font(.system(size: 9.5))
                            .foregroundStyle(pinnedGroup == group.id ? PopupLayout.accent : Color.secondary.opacity(0.55))
                    }
                    .buttonStyle(.borderless)
                    .focusable(false)
                    .help(L.zh ? "菜单栏关注此模型组" : "Pin this group in the menu bar")
                }
                HStack(alignment: .top, spacing: PopupSpacing.regular) {
                    ForEach(group.displayBuckets) { bucket in
                        quotaColumn(bucket.windowLabel, remaining: bucket.remaining, reset: bucket.resetDate,
                                    showReset: bucket.resetDate != nil,
                                    includeModePrefix: false, at: date, reveal: reveal)
                    }
                }
            }
        } else {
            HStack(alignment: .center, spacing: 8) {
                Button { pinnedGroup = group.id } label: {
                    HStack(spacing: 3) {
                        Image(systemName: pinnedGroup == group.id ? "pin.fill" : "pin")
                            .font(.system(size: 8.5))
                            .foregroundStyle(pinnedGroup == group.id ? PopupLayout.accent : Color.secondary.opacity(0.45))
                        Text(Self.compactGroupLabel(for: group))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    .frame(width: 66, alignment: .leading)
                }
                .buttonStyle(.borderless)
                .focusable(false)
                .help("\(group.displayName) · \(L.zh ? "点击在菜单栏关注此模型组" : "Pin this group in the menu bar")")

                HStack(alignment: .top, spacing: PopupSpacing.regular) {
                    ForEach(group.displayBuckets) { bucket in
                        quotaColumn(bucket.windowLabel, remaining: bucket.remaining, reset: bucket.resetDate,
                                    showReset: false,
                                    includeModePrefix: false, at: date, reveal: reveal)
                    }
                }
            }
        }
    }

    private static func compactGroupLabel(for group: AntigravityQuota.Group) -> String {
        switch group.id {
        case "gemini": return "Gemini"
        case "3p": return "Claude"
        default: return group.compactName
        }
    }

    private func quotaColumn(_ label: String?, remaining: Double?, reset: Date? = nil, showReset: Bool = true,
                             includeModePrefix: Bool = true, at date: Date, reveal: CGFloat) -> some View {
        let resetDescription = reset.map {
            AntigravityQuota.formatResetDate($0, relativeTo: date, zh: L.zh)
        } ?? ""
        return AccountQuotaColumn(label: label, includeModePrefix: includeModePrefix,
                                  usedPercent: remaining.map { 100 - $0 },
                                  resetDescription: resetDescription, showReset: showReset && reset != nil, reveal: reveal)
    }

    @ViewBuilder private var inlineStatusCards: some View {
        if store.login.intent != nil {
            loginCard
        } else if pendingJSONImport.wrappedValue {
            AntigravityJSONImportCard(
                text: $importJSONText,
                error: importJSONError,
                onPaste: {
                    if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
                        importJSONText = text
                        importJSONError = nil
                    }
                },
                onCancel: { pendingJSONImport.wrappedValue = false },
                onImport: {
                    if let error = onImportJSONText(importJSONText) {
                        importJSONError = error
                    } else {
                        pendingJSONImport.wrappedValue = false
                    }
                }
            )
        } else if pendingAddConfirmation.wrappedValue {
            AntigravityInlinePromptCard(
                symbol: "person.crop.circle.badge.plus",
                tint: PopupLayout.accent,
                title: L.zh ? "添加另一个 Google 账号" : "Add another Google account",
                detail: L.zh
                    ? "将打开 Antigravity 并跳转浏览器登录 Google。如果桌面端仅支持单账号，会先退出当前账号。"
                    : "Opens Antigravity to sign in with Google in your browser. Single-account desktops sign out first.",
                cancelTitle: L.cancel,
                confirmTitle: L.zh ? "去登录" : "Continue",
                confirmTint: PopupLayout.accent,
                onCancel: { pendingAddConfirmation.wrappedValue = false },
                onConfirm: {
                    pendingAddConfirmation.wrappedValue = false
                    Task {
                        await store.begin(.add, onAccessibilityRequired: AntigravitySwitchPrompt.openAccessibilitySettings)
                    }
                }
            )
        } else if let target = pendingSwitchAccount {
            AntigravityInlinePromptCard(
                symbol: "arrow.left.arrow.right.circle",
                tint: PopupLayout.accent,
                title: L.zh ? "切换到 \(target.displayName)" : "Switch to \(target.displayName)",
                detail: L.zh
                    ? "目标账号 \(target.email)。单账号桌面端会先退出当前登录，再通过浏览器完成切换。"
                    : "Switch to \(target.email). A single-account desktop signs out before browser sign-in.",
                cancelTitle: L.cancel,
                confirmTitle: L.zh ? "确认切换" : "Switch",
                confirmTint: PopupLayout.accent,
                onCancel: { pendingSwitchAccount = nil },
                onConfirm: {
                    pendingSwitchAccount = nil
                    Task {
                        await store.begin(.activate(target.identity),
                                          onAccessibilityRequired: AntigravitySwitchPrompt.openAccessibilitySettings)
                    }
                }
            )
        } else if store.needsAccessibilityPermission {
            AntigravityInlinePromptCard(
                symbol: "hand.raised.circle",
                tint: CodexStatusPalette.warning,
                title: L.zh ? "需要辅助功能权限" : "Accessibility access needed",
                detail: L.zh
                    ? "允许 codex-bar 打开 Antigravity 登录页并提交浏览器返回的授权码。"
                    : "Allow codex-bar to open Antigravity sign-in and submit your authorization code.",
                cancelTitle: nil,
                confirmTitle: L.zh ? "打开系统设置" : "Open Settings",
                confirmTint: CodexStatusPalette.warning,
                onCancel: nil,
                onConfirm: AntigravitySwitchPrompt.openAccessibilitySettings
            )
        } else if let issue = store.problem {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(CodexStatusPalette.warning)
                    .padding(.top, 1)
                Text(issue)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(CodexStatusPalette.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(CodexStatusPalette.warning.opacity(0.22), lineWidth: 0.75)
            }
        }
    }

    @ViewBuilder private var loginCard: some View {
        switch store.login {
        case .idle:
            EmptyView()
        case .starting:
            loginCardContainer(
                stepBadge: "1/2",
                title: L.zh ? "正在打开 Google 登录…" : "Opening Google sign-in…",
                detail: L.zh ? "正在唤起 Antigravity 并跳转浏览器登录页。" : "Launching Antigravity and opening Google sign-in.",
                isBusy: true,
                symbol: "safari",
                showsCodeEntry: false
            )
        case .waiting(let intent, let step):
            let target = switch intent {
            case .add: L.zh ? "Google 账号" : "your Google account"
            case .activate(let id): id.email
            }
            let showsCodeEntry = step == .authorizationCode || step == .browser || step == .needsDesktop
            let isBusy = step == .selected || store.sendingCode
            let stepBadge = (step == .authorizationCode || step == .selected) ? "2/2" : "1/2"
            let title = switch step {
            case .authorizationCode: L.zh ? "填写 Google 授权码" : "Enter authorization code"
            case .browser, .needsDesktop: L.zh ? "请在浏览器完成登录" : "Sign in with Google"
            case .selected: L.zh ? "正在确认账号…" : "Confirming account…"
            }
            let detail = switch step {
            case .authorizationCode:
                L.zh
                    ? "将浏览器页面给出的授权码粘贴到下方并提交，即可完成登录。"
                    : "Paste the authorization code from your browser below to finish signing in."
            case .browser, .needsDesktop:
                L.zh
                    ? "在浏览器登录 \(target) 后，如果页面显示了授权码，可直接粘贴到下方提交。"
                    : "Sign in to \(target) in your browser. If an authorization code is shown, paste it below."
            case .selected:
                L.zh
                    ? "正在等待 Antigravity 桌面确认 \(target) 的登录状态。"
                    : "Waiting for Antigravity desktop to confirm \(target)."
            }
            let symbol = step == .authorizationCode ? "key.horizontal.fill" : "safari"
            loginCardContainer(
                stepBadge: stepBadge,
                title: title,
                detail: detail,
                isBusy: isBusy,
                symbol: symbol,
                showsCodeEntry: showsCodeEntry
            )
        }
    }

    private func loginCardContainer(
        stepBadge: String,
        title: String,
        detail: String,
        isBusy: Bool,
        symbol: String,
        showsCodeEntry: Bool
    ) -> some View {
        let trimmedCode = authorizationCode.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 9) {
                Group {
                    if isBusy {
                        ProgressView()
                            .controlSize(.small)
                            .scaleEffect(0.75)
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(PopupLayout.accent)
                    }
                }
                .frame(width: 28, height: 28)
                .background(PopupLayout.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(stepBadge)
                            .font(.system(size: 9, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(PopupLayout.accent)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(PopupLayout.accent.opacity(0.12), in: Capsule())
                    }
                    Text(detail)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button { store.cancel() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                }
                .popupGlassButton(iconOnly: true)
                .help(L.cancel)
                .accessibilityLabel(L.cancel)
            }

            if showsCodeEntry {
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        SecureField(L.zh ? "粘贴授权码" : "Paste authorization code", text: $authorizationCode)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5))
                            .onSubmit(submitCode)

                        if authorizationCode.isEmpty {
                            Button { pasteAuthorizationCode() } label: {
                                HStack(spacing: 2) {
                                    Image(systemName: "doc.on.clipboard")
                                    Text(L.zh ? "粘贴" : "Paste")
                                }
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(PopupLayout.accent)
                            }
                            .buttonStyle(.borderless)
                            .focusable(false)
                            .help(L.zh ? "从剪贴板粘贴授权码" : "Paste code from clipboard")
                        } else {
                            Button { authorizationCode = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                            .focusable(false)
                            .help(L.zh ? "清空" : "Clear")
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                    }

                    Button(action: submitCode) {
                        HStack(spacing: 4) {
                            if store.sendingCode {
                                ProgressView().controlSize(.mini)
                            }
                            Text(L.zh ? "提交" : "Submit")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .frame(height: 18)
                    }
                    .popupGlassButton(tint: PopupLayout.accent, busy: store.sendingCode)
                    .disabled(trimmedCode.isEmpty || store.sendingCode)
                }

                HStack {
                    Button { Task { await store.openAuthorizationCode() } } label: {
                        Label(L.zh ? "切回 Antigravity 窗口" : "Open Antigravity window", systemImage: "arrow.up.forward.app")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .buttonStyle(.borderless)
                    .focusable(false)
                    .foregroundStyle(PopupLayout.accent)
                    Spacer()
                }
            }

            if let issue = store.problem, !store.needsAccessibilityPermission {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(CodexStatusPalette.warning)
                        .padding(.top, 1)
                    Text(issue)
                        .font(.system(size: 10))
                        .foregroundStyle(CodexStatusPalette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .background(PopupLayout.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(PopupLayout.accent.opacity(0.24), lineWidth: 0.75)
        }
    }

    private func pasteAuthorizationCode() {
        guard let text = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty else { return }
        authorizationCode = text
    }

    private func submitCode() {
        let value = authorizationCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        Task {
            if await store.submitAuthorizationCode(value) {
                authorizationCode = ""
            }
        }
    }
}

private struct AntigravityInlinePromptCard: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let cancelTitle: String?
    let confirmTitle: String
    let confirmTint: Color
    let onCancel: (() -> Void)?
    let onConfirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 8) {
                Spacer()
                if let cancelTitle, let onCancel {
                    Button(action: onCancel) {
                        Text(cancelTitle)
                            .font(.system(size: 11, weight: .medium))
                            .frame(height: 18)
                    }
                    .popupGlassButton()
                }
                Button(action: onConfirm) {
                    Text(confirmTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .frame(height: 18)
                }
                .popupGlassButton(tint: confirmTint)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .background(tint.opacity(0.055), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(0.20), lineWidth: 0.75)
        }
    }
}

private struct AntigravityJSONImportCard: View {
    @Binding var text: String
    let error: String?
    let onPaste: () -> Void
    let onCancel: () -> Void
    let onImport: () -> Void

    var body: some View {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 9) {
                Image(systemName: "doc.text.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(PopupLayout.accent)
                    .frame(width: 28, height: 28)
                    .background(PopupLayout.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L.zh ? "导入 Antigravity 账号 JSON" : "Import Antigravity JSON")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(L.zh ? "支持 Antigravity Tools 导出的账号数组或单账号 JSON。" : "Supports Antigravity Tools account arrays or single-account JSON.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                }
                .popupGlassButton(iconOnly: true)
                .help(L.cancel)
                .accessibilityLabel(L.cancel)
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .font(.system(size: 10.5, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                if text.isEmpty {
                    Text(L.zh ? #"[{"email": "...", "refresh_token": "1//..."}]"# : #"[{"email": "...", "refresh_token": "1//..."}]"#)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
            }
            .frame(height: 76)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
            }

            if let error, !error.isEmpty {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(CodexStatusPalette.warning)
                        .padding(.top, 1)
                    Text(error)
                        .font(.system(size: 10))
                        .foregroundStyle(CodexStatusPalette.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 8) {
                Button(action: onPaste) {
                    Label(L.zh ? "粘贴剪贴板" : "Paste", systemImage: "doc.on.clipboard")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.borderless)
                .focusable(false)
                .foregroundStyle(PopupLayout.accent)

                Spacer()

                Button(action: onCancel) {
                    Text(L.cancel)
                        .font(.system(size: 11, weight: .medium))
                        .frame(height: 18)
                }
                .popupGlassButton()

                Button(action: onImport) {
                    Text(L.zh ? "导入" : "Import")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(height: 18)
                }
                .popupGlassButton(tint: PopupLayout.accent)
                .disabled(trimmed.isEmpty)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .background(PopupLayout.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(PopupLayout.accent.opacity(0.22), lineWidth: 0.75)
        }
    }
}

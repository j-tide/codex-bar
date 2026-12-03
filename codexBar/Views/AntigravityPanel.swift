import AppKit
import SwiftUI

struct AntigravityPanel: View {
    @ObservedObject var store: AntigravityStore
    var now = Date()
    var visibleRefreshInterval: TimeInterval = 30
    var onReauth: (AntigravityAccount) -> Void = { _ in }
    @State private var expandedID: String?
    @State private var authorizationCode = ""
    @AppStorage("antigravity.pinnedGroup") private var pinnedGroup = "gemini"
    @EnvironmentObject private var quotaDisplay: QuotaDisplaySettings
    @Environment(\.popupLiveUpdates) private var liveUpdates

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
            if store.accounts.isEmpty && store.login == .idle && (store.problem == nil || store.needsAccessibilityPermission) {
                AccountEmptyState(hint: L.zh ? "点击下方添加或导入 Google 账号" : "Add or import a Google account below")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if let current = store.currentAccount {
                        accountRow(current,
                                   status: current.quota?.availability ?? .unread,
                                   isCached: current.quota?.isCached(at: displayDate) ?? false,
                                   at: displayDate)
                    }
                    let backups = store.backupAccounts
                    if store.accounts.count <= 2 {
                        VStack(spacing: 7) {
                            ForEach(backups) { account in
                                accountRow(account,
                                           status: account.quota?.availability ?? .unread,
                                           isCached: account.quota?.isCached(at: displayDate) ?? false,
                                           at: displayDate)
                            }
                        }
                    } else {
                        AccountPoolScrollView(accountCount: backups.count) {
                            LazyVStack(spacing: 7) {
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
                    if store.login.intent != nil || (store.problem != nil && !store.needsAccessibilityPermission) {
                        loginStatus
                    }
                    if let issue = store.quotaProblem {
                        Text(issue).font(.caption2).foregroundStyle(.secondary).lineLimit(2).help(issue)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: PopupLayout.columnWidth)
        .task {
            guard liveUpdates else { return }
            let needsDiscovery = store.accounts.isEmpty
            let hasUnread = store.accounts.contains { $0.quota == nil }
            await store.refresh(
                force: false,
                discoverIfEmpty: needsDiscovery,
                minimumInterval: (needsDiscovery || hasUnread) ? 30 : visibleRefreshInterval
            )
        }
        .onChange(of: store.login) { previous, stage in
            if case .waiting(_, .authorizationCode) = stage {} else { authorizationCode = "" }
            if case .activate(let target) = previous.intent, stage == .idle, store.currentAccount?.identity == target {
                expandedID = nil
            }
        }
        .onDisappear {
            authorizationCode = ""
            expandedID = nil
        }
    }

    private func accountRow(_ account: AntigravityAccount, status: AccountQuotaAvailability, isCached: Bool, at date: Date) -> some View {
        let isCurrent = store.currentAccount?.identity == account.identity
        let isExpired = store.isTokenExpired(for: account.identity)
        let hasCreds = store.hasCredentials(for: account.identity)
        let canRefresh = hasCreds || isCurrent
        let needsReauth = isExpired || (!hasCreds && !isCurrent)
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
        return AccountCard(title: account.displayName, email: account.email, statusColor: color, isActive: isCurrent,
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
                                   AntigravitySwitchPrompt.request(account) { Task { await store.begin(.activate(account.identity)) } }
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
        .help(account.email)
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
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    if index > 0 {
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

    private func quotaGroup(_ group: AntigravityQuota.Group, expanded: Bool, at date: Date, reveal: CGFloat) -> some View {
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
                                showReset: (expanded || store.accounts.count < 3) && bucket.resetDate != nil,
                                includeModePrefix: false, at: date, reveal: reveal)
                }
            }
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

    @ViewBuilder private var loginStatus: some View {
        switch store.login {
        case .idle: EmptyView()
        case .starting: Text(L.zh ? "正在打开桌面账号设置…" : "Opening desktop account settings…").font(.caption2)
        case .waiting(let intent, let step):
            let target = switch intent { case .add: (L.zh ? "新账号" : "the new account"); case .activate(let id): id.email }
            let guidance = switch step {
            case .authorizationCode: (L.zh ? "等待回填授权码。请将浏览器给出的授权码填回发起登录的官方窗口。" : "Waiting for the authorization code. Paste the browser’s code back into the official window that started sign-in.")
            case .browser: (L.zh ? "请在 Google 页面登录 \(target)，等待桌面确认。" : "Sign in to \(target) on Google, then wait for desktop confirmation.")
            case .needsDesktop, .selected: (L.zh ? "等待 Antigravity 桌面核对 \(target)。" : "Waiting for the desktop to confirm \(target).")
            }
            Text(guidance)
                .font(.caption2).foregroundStyle(.secondary)
            if step == .authorizationCode {
                HStack {
                    SecureField(L.zh ? "一次性授权码" : "Authorization code", text: $authorizationCode).onSubmit(submitCode)
                    Button(L.zh ? "提交授权码" : "Submit code", action: submitCode)
                        .disabled(authorizationCode.isEmpty || store.sendingCode)
                }
            }
            if step == .browser || step == .authorizationCode || step == .needsDesktop {
                Button(L.zh ? "回官方窗口填写授权码" : "Enter code in official window") { Task { await store.openAuthorizationCode() } }
                    .buttonStyle(.borderless).font(.caption)
            }
        }
        if let issue = store.problem, !store.needsAccessibilityPermission {
            Text(issue).font(.caption2).foregroundStyle(.secondary)
        }
        if store.login.intent != nil {
            Button(L.cancel) { store.cancel() }.buttonStyle(.borderless).font(.caption2)
        }
    }

    private func submitCode() {
        let value = authorizationCode
        authorizationCode = ""
        Task { await store.submitAuthorizationCode(value) }
    }
}

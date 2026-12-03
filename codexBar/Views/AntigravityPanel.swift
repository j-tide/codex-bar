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
                    let origin = isCached
                        ? (L.zh ? "缓存" : "Cached") : (L.zh ? "上次读取" : "Last read")
                    let day: Date.FormatStyle.DateStyle = Calendar.current.isDate(sample, inSameDayAs: date) ? .omitted : .numeric
                    Text("\(origin) \(sample.formatted(date: day, time: .shortened))")
                        .help(sample.formatted(date: .abbreviated, time: .standard))
                } else {
                    Text(L.zh ? "缓存" : "Cached")
                }
            }
            .font(.system(size: 9)).foregroundStyle(.secondary).fixedSize()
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
                quotaDetail(account, expanded: expanded, reveal: quotaReveal)
            }
        }
        .help(account.email)
    }

    @ViewBuilder private func quotaDetail(_ account: AntigravityAccount, expanded: Bool, reveal: CGFloat) -> some View {
        switch account.quota?.displayRows ?? .empty {
        case .groups(let groups):
            VStack(alignment: .leading, spacing: PopupSpacing.compact) {
                ForEach(groups) { group in quotaGroup(group, expanded: expanded, reveal: reveal) }
            }
        case .models(let models):
            VStack(alignment: .leading, spacing: PopupSpacing.compact) {
                ForEach(models) { model in quotaColumn(model.name, remaining: model.remaining, reveal: reveal) }
            }
        case .empty:
            quotaColumn(nil, remaining: nil, reveal: reveal)
        }
    }

    private func quotaGroup(_ group: AntigravityQuota.Group, expanded: Bool, reveal: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: PopupSpacing.compact) {
            if expanded {
                HStack {
                    Text(group.displayName).font(.caption.weight(.medium))
                    Spacer()
                    Button { pinnedGroup = group.id } label: {
                        Image(systemName: pinnedGroup == group.id ? "pin.fill" : "pin")
                    }.buttonStyle(.borderless).help(L.zh ? "菜单栏关注此模型组" : "Pin this group in the menu bar")
                }
            }
            HStack(alignment: .top, spacing: PopupSpacing.regular) {
                ForEach(group.displayBuckets) { bucket in
                    let label = expanded ? bucket.windowLabel : group.compactName + " " + bucket.windowLabel
                    quotaColumn(label, remaining: bucket.remaining, reset: bucket.resetDate,
                                showReset: expanded || store.accounts.count < 3, reveal: reveal)
                }
            }
        }
    }

    private func quotaColumn(_ label: String?, remaining: Double?, reset: Date? = nil, showReset: Bool = true,
                             reveal: CGFloat) -> some View {
        let resetDescription = reset.map {
            $0.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute()) + (L.zh ? " 重置" : " reset")
        } ?? ""
        return AccountQuotaColumn(label: label, usedPercent: remaining.map { 100 - $0 },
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

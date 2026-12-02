import AppKit
import ApplicationServices
import SwiftUI

struct AntigravityPanel: View {
    @ObservedObject var store: AntigravityStore
    var now = Date()
    @AppStorage("antigravity.inspectedAccount") private var inspectedID: String?
    @State private var expandedID: String?
    @State private var authorizationCode = ""
    @AppStorage("antigravity.pinnedGroup") private var pinnedGroup = "gemini"
    @Environment(\.popupLiveUpdates) private var liveUpdates

    var body: some View {
        let availability = store.accounts.map { $0.quota?.isAvailable(at: now) }
        let selectedID = store.accountForInspection(inspectedID)?.id
        PopupSection(title: L.zh ? "Antigravity 额度" : "Antigravity quota", spacing: 8) {
            Spacer()
            AccountAvailabilitySummary(available: availability.filter { $0 == true }.count,
                                       unavailable: availability.filter { $0 == false }.count,
                                       unknown: availability.filter { $0 == nil }.count)
        } content: {
            if store.accounts.isEmpty && store.login == .idle && (store.problem == nil || store.needsAccessibilityPermission) {
                AccountEmptyState(hint: L.zh ? "点击下方添加 Google 账号" : "Add a Google account below")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        LazyVStack(spacing: 7) {
                            ForEach(orderedAccounts) { account in
                                accountRow(account, selected: selectedID == account.id)
                            }
                        }
                        if store.login.intent != nil || store.problem != nil { loginStatus }
                        if let issue = store.quotaProblem {
                            Text(issue).font(.caption2).foregroundStyle(.secondary).lineLimit(2).help(issue)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(width: PopupLayout.columnWidth)
        .task {
            if liveUpdates { await store.refreshToolsCache() }
        }
        .task(id: store.needsAccessibilityPermission) {
            guard liveUpdates, !store.accounts.isEmpty || store.needsAccessibilityPermission else { return }
            while store.needsAccessibilityPermission && !AXIsProcessTrusted() {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
            if !Task.isCancelled { await store.checkDesktop(interactive: false) }
        }
        .onChange(of: store.login) { previous, stage in
            if case .waiting(_, .authorizationCode) = stage {} else { authorizationCode = "" }
            if case .activate(let target) = previous.intent, stage == .idle, store.currentAccount?.identity == target {
                inspectedID = nil
                expandedID = nil
            }
        }
        .onDisappear {
            authorizationCode = ""
            expandedID = nil
        }
    }

    private var orderedAccounts: [AntigravityAccount] {
        guard let first = store.accountForInspection() else { return [] }
        return [first] + store.accounts.filter { $0.id != first.id }
    }

    private func accountRow(_ account: AntigravityAccount, selected: Bool) -> some View {
        let isCurrent = store.currentAccount?.identity == account.identity
        let selectedInTools = store.currentAccount == nil && store.toolsSelection == account.identity
        let toolsLabel = L.zh ? "Tools 已选" : "Tools selected"
        let available = account.quota?.isAvailable(at: now)
        let color = available.map { $0 ? CodexStatusPalette.ok : CodexStatusPalette.unavailable } ?? Color.secondary
        let plan = account.displayPlan.map { AccountPlanBadge(antigravity: $0) }
        let compact = store.accounts.count >= 3
        let expanded = selected && (!compact || expandedID == account.id)
        return AccountCard(title: account.displayName, email: account.email, statusColor: color, isActive: isCurrent,
                           inset: true, compact: compact, inspected: selected,
                           inspectionLabel: selectedInTools ? toolsLabel : nil, plan: plan, onSelect: {
                               inspectedID = account.id
                               expandedID = expandedID == account.id ? nil : account.id
                           }) {
            if selectedInTools && !selected {
                AccountCardBadge(color: .secondary) { Text(toolsLabel) }
            }
        } actions: {
            AccountCardActions(accountName: account.email, compact: compact && !expanded, refreshing: store.refreshing,
                               refresh: {
                                   Task { await store.refresh(force: true, openDesktop: true, expectedAccount: account.identity) }
                               }, refreshLabel: L.zh ? "读取桌面额度" : "Read desktop quota",
                               activate: isCurrent ? nil : {
                                   AntigravitySwitchPrompt.request(account) { Task { await store.begin(.activate(account.identity)) } }
                               }, secondaryActivationTitle: selectedInTools ? (L.zh ? "在桌面使用" : "Use on desktop") : nil,
                               removeFromList: true, delete: { store.forget(account.identity) })
                .disabled(store.login != .idle)
        } metadata: {
            Group {
                if let date = account.quota?.observedAt {
                    let origin = account.quota?.source == .toolsCache
                        ? (L.zh ? "Tools 缓存" : "Tools cache") : (L.zh ? "上次读取" : "Last read")
                    let day: Date.FormatStyle.DateStyle = Calendar.current.isDate(date, inSameDayAs: now) ? .omitted : .numeric
                    Text("\(origin) \(date.formatted(date: day, time: .shortened))")
                        .help(date.formatted(date: .abbreviated, time: .standard))
                } else {
                    Text(L.zh ? "待读取" : "Not yet read")
                }
            }
            .font(.system(size: 9)).foregroundStyle(.secondary).fixedSize()
        } details: {
            quotaDetail(account, expanded: expanded)
        }
        .help(account.email)
    }

    @ViewBuilder private func quotaDetail(_ account: AntigravityAccount, expanded: Bool) -> some View {
        if let groups = account.quota?.groups, !groups.isEmpty {
            if expanded {
                ForEach(groups) { group in quotaGroup(group, expanded: true) }
            } else if let group = groups.first(where: { $0.id == pinnedGroup }) ?? groups.first {
                quotaGroup(group, expanded: false)
            }
        } else if let models = account.quota?.models, !models.isEmpty {
            ForEach(expanded ? models : Array(models.prefix(1))) { model in
                quotaColumn(model.name, remaining: model.remaining)
            }
        } else {
            quotaColumn(nil, remaining: nil)
        }
    }

    private func quotaGroup(_ group: AntigravityQuota.Group, expanded: Bool) -> some View {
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
                                showReset: store.accounts.count < 3)
                }
            }
        }
    }

    private func quotaColumn(_ label: String?, remaining: Double?, reset: Date? = nil, showReset: Bool = true) -> some View {
        let resetDescription = reset.map {
            $0.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute()) + (L.zh ? " 重置" : " reset")
        } ?? ""
        return AccountQuotaColumn(label: label, usedPercent: remaining.map { 100 - $0 },
                                  resetDescription: resetDescription, showReset: showReset && reset != nil)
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
            HStack {
                Button(L.zh ? "核对桌面" : "Check desktop") { Task { await store.checkDesktop(interactive: true) } }
                    .buttonStyle(.borderless)
                Button(L.cancel) { store.cancel() }.buttonStyle(.borderless)
            }.font(.caption2)
        }
    }

    private func submitCode() {
        let value = authorizationCode
        authorizationCode = ""
        Task { await store.submitAuthorizationCode(value) }
    }
}

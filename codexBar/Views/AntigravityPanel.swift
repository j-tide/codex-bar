import AppKit
import ApplicationServices
import SwiftUI

struct AntigravityPanel: View {
    @ObservedObject var store: AntigravityStore
    @State private var inspectedID: String?
    @State private var authorizationCode = ""
    @AppStorage("antigravity.pinnedGroup") private var pinnedGroup = "gemini"
    @ObservedObject private var amount = QuotaDisplaySettings.shared
    @Environment(\.popupLiveUpdates) private var liveUpdates

    var body: some View {
        PopupSection(title: L.zh ? "Antigravity 额度" : "Antigravity quota", spacing: 8) {
            Spacer()
            if store.accounts.isEmpty {
                AccountAvailabilitySummary(available: 0, unavailable: 0)
            } else {
                Button { Task { await store.refresh(force: true, openDesktop: true) } } label: {
                    RefreshIconView(isRefreshing: store.refreshing, size: 14, fontSize: 10, weight: .medium)
                }
                .buttonStyle(.borderless).focusable(false).foregroundStyle(.secondary)
                .disabled(store.refreshing || store.login != .idle)
                .help(L.zh ? "读取桌面当前账号额度" : "Read the active desktop account’s quota")
                .accessibilityLabel(L.refreshUsage)
                AccountAvailabilitySummary(available: 0, unavailable: 0, savedCount: store.accounts.count)
            }
        } content: {
            if store.accounts.isEmpty && store.login == .idle && (store.problem == nil || store.needsAccessibilityPermission) {
                AccountEmptyState(hint: L.zh ? "点击下方添加 Google 账号" : "Add a Google account below")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        LazyVStack(spacing: 7) {
                            ForEach(store.accounts) { account in
                                accountRow(account, expanded: inspected?.id == account.id)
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
        .task(id: store.needsAccessibilityPermission) {
            guard liveUpdates, !store.accounts.isEmpty || store.needsAccessibilityPermission else { return }
            while store.needsAccessibilityPermission && !AXIsProcessTrusted() {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
            if !Task.isCancelled { await store.checkDesktop(interactive: false) }
        }
        .onChange(of: store.login) { _, stage in
            if case .waiting(_, .authorizationCode) = stage {} else { authorizationCode = "" }
        }
        .onDisappear { authorizationCode = "" }
    }

    private var inspected: AntigravityAccount? {
        store.accounts.first { $0.id == inspectedID } ?? store.currentAccount ?? store.accounts.first
    }

    private func accountRow(_ account: AntigravityAccount, expanded: Bool) -> some View {
        let isCurrent = store.currentAccount?.identity == account.identity
        return AccountCard(title: account.email, statusColor: isCurrent ? CodexStatusPalette.ok : .secondary,
                           isActive: isCurrent, inset: true, compact: true, onSelect: { inspectedID = account.id }) {
            EmptyView()
        } actions: {
            if !isCurrent {
                Button(L.switchBtn) {
                    AntigravitySwitchPrompt.request(account) { Task { await store.begin(.activate(account.identity)) } }
                }
                .font(.system(size: 11))
                .popupGlassButton(tint: PopupLayout.accent, compact: true)
                .disabled(store.login != .idle)
            }
        } details: {
            if expanded { quotaDetail(account) }
        }
        .accessibilityAddTraits(expanded ? .isSelected : [])
        .contextMenu {
            Button(L.zh ? "从本机列表移除" : "Remove from this list") { store.forget(account.identity) }
                .disabled(store.login != .idle)
        }
    }

    @ViewBuilder private func quotaDetail(_ account: AntigravityAccount) -> some View {
        if let quota = account.quota {
            HStack {
                if account.identity != store.verified {
                    Text(L.zh ? "上次读数" : "Last reading").fixedSize()
                }
                Spacer(minLength: 0)
                if let date = quota.observedAt {
                    Text("\(L.zh ? "采样" : "Observed") \(date.formatted(date: .abbreviated, time: .shortened))")
                }
            }.font(.caption2).foregroundStyle(.secondary)
            if let groups = quota.groups, !groups.isEmpty {
                ForEach(groups) { group in quotaGroup(group) }
            } else if let models = quota.models, !models.isEmpty {
                ForEach(models) { model in quotaColumn(model.name, remaining: model.remaining) }
            } else { Text(L.zh ? "暂无分组读数" : "No group readings").font(.caption) }
        } else {
            Text(L.zh ? "暂无额度读数" : "Quota unavailable")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func quotaGroup(_ group: AntigravityQuota.Group) -> some View {
        VStack(alignment: .leading, spacing: PopupSpacing.compact) {
            HStack {
                Text(group.displayName).font(.caption.weight(.medium))
                Spacer()
                Button { pinnedGroup = group.id } label: {
                    Image(systemName: pinnedGroup == group.id ? "pin.fill" : "pin")
                }.buttonStyle(.borderless).help(L.zh ? "菜单栏关注此模型组" : "Pin this group in the menu bar")
            }
            HStack(alignment: .top, spacing: PopupSpacing.regular) {
                ForEach(group.buckets) { bucket in
                    quotaColumn(bucket.windowLabel, remaining: bucket.remaining, reset: bucket.resetDate)
                }
            }
        }
    }

    @ViewBuilder private func quotaColumn(_ label: String, remaining: Double?, reset: Date? = nil) -> some View {
        if let remaining {
            let used = 100 - remaining
            let resetDescription = reset.map {
                $0.formatted(.dateTime.month(.twoDigits).day(.twoDigits).hour().minute()) + (L.zh ? " 重置" : " reset")
            } ?? ""
            AccountQuotaColumn(label: label, displayPercent: amount.amountMode.displayPercent(forUsedPercent: used),
                               usedPercent: used, resetDescription: resetDescription, showReset: reset != nil)
        } else {
            Text("\(label) —").font(.system(size: 11)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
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

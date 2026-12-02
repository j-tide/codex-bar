import AppKit
import SwiftUI

struct AntigravityPanel: View {
    @ObservedObject var store: AntigravityStore
    @State private var inspectedID: String?
    @State private var authorizationCode = ""
    @AppStorage("antigravity.pinnedGroup") private var pinnedGroup = "gemini"
    @ObservedObject private var amount = QuotaDisplaySettings.shared
    @Environment(\.popupLiveUpdates) private var liveUpdates

    var body: some View {
        Group {
            if store.accounts.isEmpty {
                emptyQuotaSection
            } else {
                quotaSection
            }
        }
        .frame(width: PopupLayout.columnWidth)
        .task { if liveUpdates, !store.accounts.isEmpty { await store.checkDesktop(interactive: false) } }
        .onChange(of: store.login) { _, stage in
            if case .waiting(_, .authorizationCode) = stage {} else { authorizationCode = "" }
        }
        .onDisappear { authorizationCode = "" }
    }

    private var inspected: AntigravityAccount? {
        store.accounts.first { $0.id == inspectedID } ?? store.currentAccount ?? store.accounts.first
    }

    private var emptyQuotaSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L.zh ? "Antigravity 额度" : "Antigravity quota")
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                AccountAvailabilitySummary(available: 0, unavailable: 0)
            }
            .frame(height: 25)

            if store.login == .idle && store.problem == nil {
                AccountEmptyState(hint: L.zh ? "点击下方添加 Google 账号" : "Add a Google account below")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) { loginStatus }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var quotaSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(L.zh ? "Antigravity 额度" : "Antigravity quota").font(.system(size: 13, weight: .medium))
                Text(L.zh ? "\(store.accounts.count) 个账号" : "\(store.accounts.count) accounts")
                    .font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button { Task { await store.refresh(force: true, openDesktop: true) } } label: { Image(systemName: "macwindow") }
                    .buttonStyle(.borderless).disabled(store.refreshing || store.login != .idle)
                    .help(L.zh ? "读取桌面当前账号额度" : "Read the active desktop account’s quota")
                    .accessibilityLabel(L.zh ? "读取桌面额度" : "Read desktop quota")
                Text(amount.amountMode.shortLabel).font(.caption2).foregroundStyle(.secondary)
            }.frame(height: 25)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    LazyVStack(spacing: 4) {
                        ForEach(store.accounts) { account in
                            accountRow(account, selected: inspected?.id == account.id)
                        }
                    }
                    if store.login.intent != nil || store.problem != nil { loginStatus }
                    if let issue = store.quotaProblem {
                        Text(issue).font(.caption2).foregroundStyle(.secondary).lineLimit(2).help(issue)
                    }
                    if let inspected {
                        Divider()
                        quotaDetail(inspected)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(14).frame(maxHeight: .infinity, alignment: .top)
    }

    private func accountRow(_ account: AntigravityAccount, selected: Bool) -> some View {
        let isCurrent = store.currentAccount?.identity == account.identity
        return HStack(spacing: 8) {
            Button { inspectedID = account.id } label: {
                HStack(spacing: 6) {
                    Image(systemName: isCurrent ? "checkmark.circle.fill" : "person.crop.circle")
                        .foregroundStyle(isCurrent ? CodexStatusPalette.ok : .secondary)
                        .accessibilityHidden(true)
                    Text(account.email).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    if isCurrent {
                        Text(L.zh ? "桌面当前" : "Active in desktop")
                            .font(.caption2).foregroundStyle(CodexStatusPalette.ok).fixedSize()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(account.email)

            if !isCurrent {
                Button(L.zh ? "切换…" : "Switch…") {
                    AntigravitySwitchPrompt.request(account) { Task { await store.begin(.activate(account.identity)) } }
                }
                .buttonStyle(.borderless)
                .disabled(store.login != .idle)
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 30)
        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? PopupLayout.accent.opacity(0.12) : .clear))
        .contextMenu {
            Button(L.zh ? "从本机列表移除" : "Remove from this list") { store.forget(account.identity) }
                .disabled(store.login != .idle)
        }
    }

    @ViewBuilder private func quotaDetail(_ account: AntigravityAccount) -> some View {
        if let quota = account.quota {
            HStack {
                Text(account.email).lineLimit(1).truncationMode(.middle)
                Spacer()
                if account.identity != store.verified {
                    Text(L.zh ? "上次读数" : "Last reading").fixedSize()
                }
            }.font(.caption2).foregroundStyle(.secondary)
            if let date = quota.observedAt {
                Text("\(L.zh ? "采样" : "Observed") \(date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if let groups = quota.groups, !groups.isEmpty {
                ForEach(groups) { group in quotaGroup(group) }
            } else if let models = quota.models, !models.isEmpty {
                ForEach(models) { model in
                    HStack { Text(model.name).lineLimit(1); Spacer(); Text(percent(model.remaining)).monospacedDigit() }
                        .font(.caption)
                }
            } else { Text(L.zh ? "暂无分组读数" : "No group readings").font(.caption) }
        } else {
            Text(L.zh ? "所选账号暂无额度读数" : "Quota unavailable for the selected account")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func quotaGroup(_ group: AntigravityQuota.Group) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(group.displayName).font(.caption.weight(.medium))
                Spacer()
                Button { pinnedGroup = group.id } label: {
                    Image(systemName: pinnedGroup == group.id ? "pin.fill" : "pin")
                }.buttonStyle(.borderless).help(L.zh ? "菜单栏关注此模型组" : "Pin this group in the menu bar")
            }
            ForEach(group.buckets) { bucket in
                HStack {
                    Text(bucket.windowLabel)
                    if let date = bucket.resetDate {
                        Text(date, style: .relative).foregroundStyle(.secondary)
                            .help(date.formatted(date: .abbreviated, time: .shortened))
                    }
                    Spacer()
                    Text(percent(bucket.remaining)).monospacedDigit()
                }.font(.caption2)
                if let remaining = bucket.remaining {
                    ProgressView(value: amount.amountMode.displayPercent(forUsedPercent: 100 - remaining), total: 100)
                        .controlSize(.mini)
                }
            }
        }
    }

    private func percent(_ remaining: Double?) -> String {
        guard let remaining else { return "—" }
        return "\(Int(amount.amountMode.displayPercent(forUsedPercent: 100 - remaining).rounded()))%"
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
        if let issue = store.problem {
            Text(issue).font(.caption2).foregroundStyle(.secondary)
            if issue == NativeAntigravityError.accessibility.localizedDescription {
                Button(L.zh ? "打开辅助功能设置" : "Open Accessibility settings", action: AntigravitySwitchPrompt.openAccessibilitySettings)
                    .buttonStyle(.borderless).font(.caption)
            }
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

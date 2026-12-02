import AppKit
import SwiftUI

struct AntigravityPanel: View {
    private enum Expansion { case current, account(String), collapsed }
    @ObservedObject var store: AntigravityStore
    @State private var expansion: Expansion = .current
    @State private var authorizationCode = ""
    @AppStorage("antigravity.pinnedGroup") private var pinnedGroup = "gemini"
    @ObservedObject private var amount = QuotaDisplaySettings.shared
    @Environment(\.popupLiveUpdates) private var liveUpdates

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L.zh ? "账号" : "Accounts").font(.system(size: 13, weight: .medium))
                Spacer()
                if !store.accounts.isEmpty {
                    Text("\(store.accounts.count)").font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                }
            }.frame(height: 25)
            if store.accounts.isEmpty {
                Text(L.zh ? "暂无账号" : "No accounts").font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(orderedAccounts) { account in
                            accountRow(account)
                            if expandedID == account.id { quotaDetails(account) }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if store.login != .idle || store.problem != nil { loginStatus }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("antigravity-accounts")
        .task { if liveUpdates, !store.accounts.isEmpty { await store.checkDesktop(interactive: false) } }
        .onChange(of: store.verified) { _, identity in if identity != nil { expansion = .current } }
        .onChange(of: store.login) { _, stage in
            if case .waiting(_, .authorizationCode) = stage {} else { authorizationCode = "" }
        }
        .onDisappear { authorizationCode = "" }
    }

    private var orderedAccounts: [AntigravityAccount] {
        guard let current = store.currentAccount else { return store.accounts }
        return [current] + store.accounts.filter { $0.id != current.id }
    }

    private var expandedID: String? {
        switch expansion {
        case .current: return orderedAccounts.first?.id
        case .account(let id): return store.accounts.contains(where: { $0.id == id }) ? id : orderedAccounts.first?.id
        case .collapsed: return nil
        }
    }

    private func accountRow(_ account: AntigravityAccount) -> some View {
        HStack(spacing: 6) {
            Button {
                expansion = expandedID == account.id ? .collapsed : .account(account.id)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: expandedID == account.id ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold)).frame(width: 10).foregroundStyle(.secondary)
                    Text(account.email).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expandedID == account.id ? (L.zh ? "已展开" : "Expanded") : (L.zh ? "已收起" : "Collapsed"))
            .help(account.email)
            if store.currentAccount?.id == account.id {
                Text(L.zh ? "当前" : "Current").font(.caption2).foregroundStyle(.secondary)
            } else {
                Button(L.zh ? "切换…" : "Switch…") {
                    AntigravitySwitchPrompt.request(account) { Task { await store.begin(.activate(account.identity)) } }
                }.buttonStyle(.borderless).disabled(store.login != .idle)
            }
        }
        .padding(5)
        .contextMenu {
            Button(L.zh ? "从本机列表移除" : "Remove from this list") { store.forget(account.identity) }
                .disabled(store.login != .idle)
        }
    }

    private func quotaDetails(_ account: AntigravityAccount) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(account.identity == store.verified ? (L.zh ? "模型组额度" : "Model group quotas") : (L.zh ? "上次读数" : "Last reading"))
                Spacer()
                if store.verified == nil || store.verified == account.identity {
                    Button { Task { await store.refresh(force: true, openDesktop: true) } } label: { Image(systemName: "macwindow") }
                        .buttonStyle(.borderless).disabled(store.refreshing || store.login != .idle)
                        .help(L.zh ? "读取桌面额度" : "Read desktop quota").accessibilityLabel(L.zh ? "读取桌面额度" : "Read desktop quota")
                }
                Text(amount.amountMode.shortLabel)
            }.font(.caption2).foregroundStyle(.secondary)
            if let issue = store.quotaProblem, store.currentAccount?.id == account.id {
                Text(issue).font(.caption2).foregroundStyle(.secondary).lineLimit(2).help(issue)
            }
            if let quota = account.quota {
                if let date = quota.observedAt {
                    Text("\(L.zh ? "采样" : "Observed") \(date.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if let groups = quota.groups, !groups.isEmpty {
                    ForEach(groups) { group in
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
                } else if let models = quota.models, !models.isEmpty {
                    ForEach(models) { model in
                        HStack { Text(model.name).lineLimit(1); Spacer(); Text(percent(model.remaining)).monospacedDigit() }
                            .font(.caption)
                    }
                } else { Text(L.zh ? "暂无分组读数" : "No group readings") }
            } else {
                Text(L.zh ? "暂无额度读数" : "Quota unavailable").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.06)))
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
                Button(L.zh ? "打开辅助功能设置" : "Open Accessibility settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }.buttonStyle(.borderless).font(.caption)
            }
        }
        HStack {
            Button(L.zh ? "核对桌面" : "Check desktop") { Task { await store.checkDesktop(interactive: true) } }
                .buttonStyle(.borderless)
            if store.login.intent != nil {
                Button(L.cancel) { store.cancel() }.buttonStyle(.borderless)
            }
        }.font(.caption2)
    }

    private func submitCode() {
        let value = authorizationCode
        authorizationCode = ""
        Task { await store.submitAuthorizationCode(value) }
    }
}

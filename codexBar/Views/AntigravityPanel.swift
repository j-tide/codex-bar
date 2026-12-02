import AppKit
import SwiftUI

struct AntigravityPanel: View {
    @ObservedObject var store: AntigravityStore
    @ObservedObject var switcher = AntigravityDesktopSwitch.shared
    @State private var editing = false
    @State private var portText = ""
    @State private var key = ""
    @State private var error: String?
    @State private var inspectedID: String?
    @AppStorage("antigravity.pinnedGroup") private var pinnedGroup = "gemini"
    @ObservedObject private var amount = QuotaDisplaySettings.shared

    var body: some View {
        Group {
            if !store.enabled || editing {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.zh ? "连接本机 Antigravity Tools" : "Connect local Antigravity Tools").font(.headline)
                    HStack {
                        TextField(L.zh ? "本机端口" : "Local port", text: $portText)
                            .frame(width: 85).accessibilityLabel(L.zh ? "本机端口" : "Local port")
                        SecureField(L.zh ? "Tools 管理密钥" : "Tools admin key", text: $key)
                            .frame(maxWidth: 240).onSubmit(connect)
                        Button(L.zh ? "连接" : "Connect", action: connect)
                            .disabled(store.refreshing || key.isEmpty || Int(portText) == nil)
                        if store.enabled { Button(L.cancel) { editing = false; key = ""; error = nil } }
                    }
                    Text(L.zh ? "管理服务地址为本机 127.0.0.1，密钥保存在 macOS 钥匙串。" : "Uses the service on 127.0.0.1 and stores its key in macOS Keychain.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let message = error ?? store.connectionError {
                        Text(message).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .top, spacing: 0) {
                    quotaSection.frame(width: PopupLayout.columnWidth)
                    Divider().frame(width: 1)
                    accountSection.frame(width: PopupLayout.columnWidth)
                }
            }
        }
        .onAppear { portText = String(store.port) }
    }

    static func inspectedAccount(id: String?, in directory: AntigravityAccountDirectory?) -> AntigravityAccount? {
        directory?.account(id) ?? directory?.account(directory?.managerAccountID) ?? directory?.accounts.first
    }

    private var inspected: AntigravityAccount? {
        Self.inspectedAccount(id: inspectedID ?? switcher.confirmedAccount(in: store)?.id, in: store.directory)
    }

    private var quotaSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(L.zh ? "模型组额度" : "Model group quotas").font(.system(size: 13, weight: .medium))
                Spacer()
                Text(amount.amountMode.shortLabel).font(.caption2).foregroundStyle(.secondary)
            }
            if let inspected {
                Text(inspected.email).lineLimit(1).truncationMode(.middle).font(.caption2).foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if let quota = inspected.quota {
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
                        } else { Text(L.zh ? "暂无额度读数" : "Quota unavailable") }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            } else { Text(L.zh ? "暂无可查看的账号" : "No managed accounts").font(.caption).foregroundStyle(.secondary) }
        }.padding(14).frame(maxHeight: .infinity, alignment: .top)
    }

    private func percent(_ remaining: Double?) -> String {
        guard let remaining else { return "—" }
        return "\(Int(amount.amountMode.displayPercent(forUsedPercent: 100 - remaining).rounded()))%"
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(L.zh ? "Antigravity 账号" : "Antigravity accounts").font(.system(size: 13, weight: .medium))
                Spacer()
                Menu {
                    Button(L.zh ? "打开 Tools 管理账号" : "Manage accounts in Tools", action: openTools)
                    Button(L.zh ? "连接设置" : "Connection settings") { editing = true; error = nil }
                    Button(L.zh ? "断开本机连接" : "Disconnect Tools") {
                        do { try store.disconnect(); inspectedID = nil; key = ""; error = nil }
                        catch { self.error = error.localizedDescription }
                    }
                } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
            }
            if let message = error ?? store.connectionError { Text(message).font(.caption2).foregroundStyle(.secondary) }
            switch switcher.visibleState(in: store) {
            case .sending: Text(L.zh ? "正在请求桌面切换…" : "Requesting a desktop switch…").font(.caption2)
            case .waiting: Text(L.zh ? "桌面身份待核对" : "Desktop identity pending").font(.caption2)
            case .rejected(let reason): Text(reason).font(.caption2).foregroundStyle(.secondary)
            case .idle: EmptyView()
            }
            if let accounts = store.directory?.accounts, !accounts.isEmpty {
                HStack {
                    Button(L.zh ? "打开桌面核对" : "Check in desktop") {
                        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.antigravity") else {
                            error = L.zh ? "未找到 Antigravity 桌面应用。" : "Antigravity desktop app not found."
                            return
                        }
                        NSWorkspace.shared.open(url)
                    }.buttonStyle(.borderless)
                    Menu(L.zh ? "记录核对结果…" : "Record desktop account…") {
                        ForEach(accounts) { account in
                            Button(account.email) { confirmObserved(account) }
                        }
                    }.menuStyle(.borderlessButton).fixedSize()
                }.font(.caption2)
            }
            ScrollView {
                VStack(spacing: 7) {
                    ForEach(store.directory?.accounts ?? []) { account in
                        HStack(spacing: 6) {
                            Button { inspectedID = account.id } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(account.displayName).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.middle)
                                    if account.displayName != account.email { Text(account.email).font(.caption2).lineLimit(1).truncationMode(.middle) }
                                    if switcher.confirmedAccount(in: store)?.id == account.id {
                                        Text(L.zh ? "桌面已人工核对" : "Checked in desktop").font(.caption2).foregroundStyle(.secondary)
                                    } else if store.directory?.managerAccountID == account.id {
                                        Text(L.zh ? "Tools 已选" : "Selected in Tools").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain).help(L.zh ? "查看此账号额度" : "Inspect this account’s quota")
                            Button(L.zh ? "切换…" : "Switch…") {
                                AntigravitySwitchPrompt.request(account) { id in Task { await switcher.select(id, in: store) } }
                            }.buttonStyle(.borderless).disabled(!account.canSelect || switchPending)
                            Button { Task { await store.refresh(force: true, accountID: account.id) } } label: {
                                Image(systemName: "arrow.clockwise")
                            }.buttonStyle(.borderless).disabled(store.refreshing).help(L.refreshUsage)
                        }
                        .padding(6).background(RoundedRectangle(cornerRadius: 6).fill(inspected?.id == account.id ? Color.accentColor.opacity(0.12) : Color.clear))
                    }
                    if store.directory?.accounts.isEmpty == true {
                        Button(L.zh ? "打开 Tools 添加账号" : "Add accounts in Tools", action: openTools)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(14).frame(maxHeight: .infinity, alignment: .top)
    }

    private func confirmObserved(_ account: AntigravityAccount) {
        let alert = NSAlert()
        alert.messageText = L.zh ? "已在 Antigravity 桌面看到这个账号？" : "Did you see this account in Antigravity desktop?"
        alert.informativeText = account.email
        alert.addButton(withTitle: L.cancel)
        alert.addButton(withTitle: L.zh ? "已在桌面核对" : "Confirmed in desktop")
        if PopupModalPresenter.run({ alert.runModal() }) == .alertSecondButtonReturn {
            switcher.confirmFromDesktop(account.id, in: store)
        }
    }

    private var switchPending: Bool {
        switch switcher.visibleState(in: store) { case .sending, .waiting: true; default: false }
    }

    private func openTools() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.lbjlaq.antigravity-tools") else {
            error = L.zh ? "未找到 Antigravity Tools。" : "Antigravity Tools is unavailable."
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, failure in
            if let failure { Task { @MainActor in self.error = failure.localizedDescription } }
        }
    }

    private func connect() {
        guard let port = Int(portText) else { return }
        error = nil
        Task {
            do {
                try await store.connect(port: port, key: key)
                key = ""
                editing = false
            } catch { self.error = error.localizedDescription }
        }
    }
}

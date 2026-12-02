import SwiftUI

struct AntigravityPanel: View {
    private enum Expansion { case current, account(String), collapsed }
    @ObservedObject var store: AntigravityStore
    @State private var expansion: Expansion = .current
    let onSwitchAccount: (AntigravityAccount) -> Void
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
                Text(L.noAccounts).font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    let rows = orderedAccounts
                    let expanded = expandedID(in: rows)
                    let current = store.currentAccount?.id
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(rows) { account in
                            accountRow(account, isCurrent: current == account.id, isExpanded: expanded == account.id)
                            if expanded == account.id { quotaDetails(account) }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("antigravity-accounts")
        .task { if liveUpdates, !store.accounts.isEmpty { await store.checkDesktop(interactive: false) } }
        .onChange(of: store.verified) { _, identity in if identity != nil { expansion = .current } }
    }

    private var orderedAccounts: [AntigravityAccount] {
        guard let current = store.currentAccount else { return store.accounts }
        return [current] + store.accounts.filter { $0.id != current.id }
    }

    private func expandedID(in rows: [AntigravityAccount]) -> String? {
        switch expansion {
        case .current: return rows.first?.id
        case .account(let id): return rows.contains(where: { $0.id == id }) ? id : rows.first?.id
        case .collapsed: return nil
        }
    }

    private func accountRow(_ account: AntigravityAccount, isCurrent: Bool, isExpanded: Bool) -> some View {
        HStack(spacing: 6) {
            Button {
                expansion = isExpanded ? .collapsed : .account(account.id)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold)).frame(width: 10).foregroundStyle(.secondary)
                    Text(account.email).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? (L.zh ? "已展开" : "Expanded") : (L.zh ? "已收起" : "Collapsed"))
            .help(account.email)
            if isCurrent {
                Text(L.zh ? "当前" : "Current").font(.caption2).foregroundStyle(.secondary)
            } else {
                Button(L.zh ? "切换…" : "Switch…") {
                    onSwitchAccount(account)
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
            if let issue = store.quotaProblem, store.verified == nil || store.verified == account.identity {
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
}

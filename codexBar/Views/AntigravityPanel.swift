import AppKit
import SwiftUI

enum AntigravityImportMode {
    case json, refreshToken
}

struct AntigravityPanel: View {
    @ObservedObject var store: AntigravityStore
    var now = Date()
    var visibleRefreshInterval: TimeInterval = 30
    var pendingAddConfirmation: Binding<Bool> = .constant(false)
    var pendingImport: Binding<AntigravityImportMode?> = .constant(nil)
    var expandedAccountID: Binding<String?>? = nil
    var onReauth: (AntigravityAccount) -> Void = { _ in }
    var onImportJSONText: (String) -> String? = { _ in nil }
    var onImportRefreshTokens: (String) async -> String? = { _ in nil }
    @State private var localExpandedID: String?
    private var expandedID: String? {
        get {
            if let expandedAccountID { return expandedAccountID.wrappedValue }
            return localExpandedID
        }
        nonmutating set {
            if let expandedAccountID {
                expandedAccountID.wrappedValue = newValue
            } else {
                localExpandedID = newValue
            }
        }
    }
    @State private var authorizationCode = ""
    @State private var importText = ""
    @State private var importError: String?
    @AppStorage(PanelPreferences.pinnedGroupKey) private var pinnedGroup = PanelPreferences.defaultPinnedGroup
    @EnvironmentObject private var quotaDisplay: QuotaDisplaySettings
    @Environment(\.popupLiveUpdates) private var liveUpdates
    @Environment(\.popupReduceMotion) private var reduceMotion
    @Environment(\.popupIsVisible) private var popupIsVisible

    private var hasInlineCard: Bool {
        store.login.intent != nil
            || pendingAddConfirmation.wrappedValue
            || pendingImport.wrappedValue != nil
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
                                        accountRow(current, at: displayDate)
                                    }
                                    ForEach(backups) { account in
                                        accountRow(account, at: displayDate)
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
                                    accountRow(current, at: displayDate)
                                }
                                .scrollIndicators(.hidden)
                                .scrollBounceBehavior(.basedOnSize)
                                .frame(maxHeight: .infinity)
                            } else {
                                accountRow(current, at: displayDate)
                            }
                        }
                        if !backups.isEmpty {
                            AccountPoolScrollView(accountCount: backups.count, showFooter: false) {
                                VStack(spacing: useCompactBackups ? 6 : 7) {
                                    ForEach(backups) { account in
                                        accountRow(account, at: displayDate)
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
            }
        }
        .frame(width: PopupLayout.columnWidth)
        .onChange(of: store.login) { previous, stage in
            if stage != .idle {
                pendingAddConfirmation.wrappedValue = false
                pendingImport.wrappedValue = nil
            }
            if stage.intent != nil {
                expandedID = nil
            }
            if case .waiting(_, let step) = stage,
               step == .authorizationCode || step == .browser || step == .needsDesktop {
            } else {
                authorizationCode = ""
            }
            if case .activate(let target) = previous.intent, stage == .idle, store.currentAccount?.identity == target {
                expandedID = nil
            }
            if case .switching(let target) = previous, stage == .idle,
               store.currentAccount?.identity == target, expandedID == target.email {
                expandedID = nil
            }
        }
        .onChange(of: pendingAddConfirmation.wrappedValue) { _, isPending in
            if isPending {
                pendingImport.wrappedValue = nil
                expandedID = nil
            }
        }
        .onChange(of: pendingImport.wrappedValue) { _, mode in
            importText = ""
            importError = nil
            if mode != nil {
                pendingAddConfirmation.wrappedValue = false
                expandedID = nil
            }
        }
        .onChange(of: popupIsVisible, initial: true) { wasVisible, visible in
            guard visible else {
                if wasVisible { resetTransientState() }
                return
            }
            guard liveUpdates else { return }
            let needsDiscovery = store.accounts.isEmpty
            let hasUnread = store.accounts.contains { $0.quota == nil }
            let interval = (needsDiscovery || hasUnread) ? 30 : visibleRefreshInterval
            // Keep the in-flight quota read alive when the popup closes.
            Task { [store] in
                await store.refresh(discoverIfEmpty: needsDiscovery, minimumInterval: interval, confirmDesktopIfNeeded: true)
            }
        }
        .onDisappear {
            resetTransientState()
        }
    }

    private func resetTransientState() {
        authorizationCode = ""
        expandedID = nil
        pendingAddConfirmation.wrappedValue = false
        pendingImport.wrappedValue = nil
        importText = ""
        importError = nil
    }

    private func accountRow(_ account: AntigravityAccount, at date: Date) -> AccountCard {
        let status = account.quota?.availability ?? .unread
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
        let canToggle = Self.canToggleDetails(isCurrent: isCurrent, compact: compact)
        return AccountCard(
            title: account.displayName, email: account.email, statusColor: color, isActive: isCurrent,
            inset: true, compact: compact, plan: plan, hasQuotaReadings: !isExpired && account.quota?.hasReadings == true,
            isExpanded: expanded, onToggleDetails: canToggle ? {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.24, extraBounce: 0)) {
                    expandedID = expanded ? nil : account.id
                }
            } : nil,
            now: date, quotas: (account.quota?.displayRows ?? .empty).cardSections(pinnedGroup: pinnedGroup) { pinnedGroup = $0 },
            validity: subscriptionValidity(account),
            actions: .init(accountName: account.email, refreshing: isRowRefreshing,
                           refresh: (!isExpired && canRefresh) ? { Task { await store.refreshAccount(account.identity) } } : nil,
                           reauthorize: needsReauth ? { onReauth(account) } : nil,
                           activate: isCurrent ? nil : {
                               pendingAddConfirmation.wrappedValue = false
                               pendingImport.wrappedValue = nil
                               Task { await store.switchAccount(to: account.identity) }
                           }, switching: store.login == .switching(account.identity),
                           disabled: store.login != .idle || store.isImportingRefreshTokens,
                           removeFromList: true, delete: { store.forget(account.identity) }),
            issue: isExpired ? .expired : nil, summary: compactQuotaSummary(account, status: status, isExpired: isExpired)
        )
    }

    static func canToggleDetails(isCurrent: Bool, compact: Bool) -> Bool {
        !isCurrent && compact
    }

    static func compactGroupInitial(for group: AntigravityQuota.Group) -> String {
        switch group.id {
        case "gemini": return "G"
        case "3p": return "C"
        default: return group.shortName
        }
    }

    static func compactGroupSummary(for group: AntigravityQuota.Group, amountMode: QuotaAmountMode) -> AccountCard.SummaryReading {
        let label = compactGroupInitial(for: group)
        guard let minRemaining = group.buckets.compactMap(\.remaining).min() else {
            return .init(label: label, percentText: "—", usedPercent: nil)
        }
        let usedPercent = 100 - minRemaining
        let displayed = Int(amountMode.displayPercent(forUsedPercent: usedPercent).rounded())
        return .init(label: label, percentText: "\(displayed)%", usedPercent: usedPercent)
    }

    private func compactQuotaSummary(_ account: AntigravityAccount, status: AccountQuotaAvailability, isExpired: Bool) -> AccountCard.Summary {
        if isExpired { return .expired }
        if status == .unread { return .unread }
        switch account.quota?.displayRows ?? .empty {
        case .groups(let groups):
            return .readings(groups.prefix(2).map { Self.compactGroupSummary(for: $0, amountMode: quotaDisplay.amountMode) })
        case .models(let models):
            let used = models.compactMap(\.remaining).min().map { 100 - $0 }
            let percent = used.map { "\(Int(quotaDisplay.amountMode.displayPercent(forUsedPercent: $0).rounded()))%" }
            return .readings([.init(label: "", percentText: percent ?? "—", usedPercent: used)])
        case .empty:
            return .readings([.init(label: "", percentText: "—", usedPercent: nil)])
        }
    }

    private func subscriptionValidity(_ account: AntigravityAccount) -> AccountCard.Validity {
        let calendar = Calendar(identifier: .gregorian)
        let date = account.subscriptionValidThrough.flatMap { calendar.date(from: $0) }
        let label = date.map { date in
            let formatted = date.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits))
            return L.zh ? "有效期至 \(formatted)" : "Valid through \(formatted)"
        } ?? (L.zh ? "有效期未设置" : "Validity not set")
        return .init(text: label, help: L.zh ? "点击填写订阅有效期" : "Edit the subscription validity date",
                     edit: { editSubscriptionValidity(for: account, date: date) })
    }

    private func editSubscriptionValidity(for account: AntigravityAccount, date: Date?) {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = .yearMonthDay
        picker.dateValue = date ?? Date()
        picker.sizeToFit()

        let alert = NSAlert()
        alert.messageText = L.zh ? "设置订阅有效期" : "Set subscription validity"
        alert.informativeText = account.email
        alert.accessoryView = picker
        alert.addButton(withTitle: L.zh ? "保存" : "Save")
        alert.addButton(withTitle: L.cancel)
        if date != nil {
            alert.addButton(withTitle: L.zh ? "清除日期" : "Clear date")
        }

        let result = PopupModalPresenter.run { alert.runModal() }
        if result == .alertFirstButtonReturn {
            picker.validateEditing()
            store.setSubscriptionValidThrough(picker.dateValue, for: account.identity)
        } else if result == .alertThirdButtonReturn {
            store.setSubscriptionValidThrough(nil, for: account.identity)
        }
    }

    @ViewBuilder private var inlineStatusCards: some View {
        if store.login.intent != nil {
            loginCard
        } else if let mode = pendingImport.wrappedValue {
            AntigravityImportCard(
                mode: mode,
                text: $importText,
                error: importError,
                submitting: store.isImportingRefreshTokens,
                onPaste: {
                    if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
                        importText = text
                        importError = nil
                    }
                },
                onCancel: { pendingImport.wrappedValue = nil },
                onImport: { submitImport(mode) }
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
                        await store.begin(.add, onAccessibilityRequired: AntigravityAccessibilityPrompt.show(resuming:))
                    }
                }
            )
        } else if store.needsAccessibilityPermission {
            AntigravityInlinePromptCard(
                symbol: "hand.raised.circle",
                tint: CodexStatusPalette.warning,
                title: L.zh ? "需要辅助功能权限" : "Accessibility access needed",
                detail: L.zh
                    ? "允许 Gauge 打开 Antigravity 登录页并提交浏览器返回的授权码。"
                    : "Allow Gauge to open Antigravity sign-in and submit your authorization code.",
                cancelTitle: nil,
                confirmTitle: L.zh ? "设置辅助功能" : "Set Up Accessibility",
                confirmTint: CodexStatusPalette.warning,
                onCancel: nil,
                onConfirm: AntigravityAccessibilityPrompt.show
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

    private func submitImport(_ mode: AntigravityImportMode) {
        let text = importText
        importError = nil
        if mode == .json {
            importError = onImportJSONText(text)
            if importError == nil { pendingImport.wrappedValue = nil }
            return
        }
        Task {
            let error = await onImportRefreshTokens(text)
            guard pendingImport.wrappedValue == mode else { return }
            importError = error
            if error == nil { pendingImport.wrappedValue = nil }
        }
    }

    @ViewBuilder private var loginCard: some View {
        switch store.login {
        case .idle, .switching:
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
            case .browser: L.zh ? "请在浏览器完成登录" : "Sign in with Google"
            case .needsDesktop:
                intent == .add
                    ? (L.zh ? "请在 Antigravity 中登录" : "Sign in in Antigravity")
                    : (L.zh ? "请在 Antigravity 中完成切换" : "Finish switching in Antigravity")
            case .selected: L.zh ? "正在确认账号…" : "Confirming account…"
            }
            let detail = switch step {
            case .authorizationCode:
                L.zh
                    ? "将浏览器页面给出的授权码粘贴到下方并提交，即可完成登录。"
                    : "Paste the authorization code from your browser below to finish signing in."
            case .browser:
                L.zh
                    ? "在浏览器登录 \(target) 后，无需授权码可直接点「已完成登录」确认；若显示了授权码，请粘贴到下方提交。"
                    : "Sign in to \(target) in your browser. Click 'I've signed in' once done, or paste an authorization code below if shown."
            case .needsDesktop:
                L.zh
                    ? "未能自动定位到登录页。请点击下方「切回 Antigravity 窗口」，在「设置 → 账号」中切换到 \(target)（若出现授权码页，也可直接粘贴到下方提交）。"
                    : "Could not open sign-in automatically. Open Antigravity, go to Settings → Account, and switch to \(target) (or paste an authorization code below)."
            case .selected:
                L.zh
                    ? "正在等待 Antigravity 桌面确认 \(target) 的登录状态。"
                    : "Waiting for Antigravity desktop to confirm \(target)."
            }
            let symbol = switch step {
            case .authorizationCode: "key.horizontal.fill"
            case .needsDesktop: "macwindow"
            case .browser, .selected: "safari"
            }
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

                Button {
                    store.cancel()
                    Task { await store.refresh(force: true, desktopMode: .passive, discoverIfEmpty: true) }
                } label: {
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
                    Button { Task { await store.verifyPendingLogin() } } label: {
                        HStack(spacing: 4) {
                            if store.verifyingLogin {
                                ProgressView()
                                    .controlSize(.mini)
                                    .scaleEffect(0.75)
                            } else {
                                Image(systemName: "checkmark.circle")
                                    .font(.system(size: 10.5, weight: .medium))
                            }
                            Text(L.zh ? "已完成登录" : "I've signed in")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                    }
                    .buttonStyle(.borderless)
                    .focusable(false)
                    .foregroundStyle(PopupLayout.accent)
                    .disabled(store.verifyingLogin || store.sendingCode)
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

private struct AntigravityImportCard: View {
    let mode: AntigravityImportMode
    @Binding var text: String
    let error: String?
    let submitting: Bool
    let onPaste: () -> Void
    let onCancel: () -> Void
    let onImport: () -> Void

    private var title: String {
        switch mode {
        case .json: L.zh ? "导入 Antigravity 账号 JSON" : "Import Antigravity JSON"
        case .refreshToken: L.zh ? "导入 Refresh Token" : "Import Refresh Tokens"
        }
    }

    private var detail: String {
        switch mode {
        case .json:
            L.zh ? "支持 Antigravity Tools 导出的账号数组或单账号 JSON。" : "Supports Antigravity Tools account arrays or single-account JSON."
        case .refreshToken:
            L.zh ? "可粘贴单个 Token、含 refresh_token 的 JSON 或文本，支持批量导入。"
                : "Paste one or more tokens, JSON with refresh_token fields, or text containing tokens."
        }
    }

    var body: some View {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 9) {
                Image(systemName: mode == .json ? "doc.text.fill" : "key")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(PopupLayout.accent)
                    .frame(width: 28, height: 28)
                    .background(PopupLayout.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(detail)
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
                .disabled(submitting)
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .font(.system(size: 10.5, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .accessibilityLabel(title)
                    .disabled(submitting)
                if text.isEmpty {
                    Text(mode == .json ? #"[{"email": "...", "refresh_token": "1//..."}]"# : "1//…")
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
                .disabled(submitting)

                Spacer()

                Button(action: onCancel) {
                    Text(L.cancel)
                        .font(.system(size: 11, weight: .medium))
                        .frame(height: 18)
                }
                .popupGlassButton()
                .disabled(submitting)

                Button(action: onImport) {
                    Text(submitting ? (L.zh ? "正在验证…" : "Verifying…") : (L.zh ? "导入" : "Import"))
                        .font(.system(size: 11, weight: .semibold))
                        .frame(height: 18)
                }
                .popupGlassButton(tint: PopupLayout.accent)
                .disabled(submitting || trimmed.isEmpty)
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

extension AntigravityQuota.DisplayRows {
    func cardSections(pinnedGroup: String, onPin: @escaping (String) -> Void) -> [AccountQuotaSection] {
        switch self {
        case .groups(let groups):
            return groups.map { group in
                let symbol = switch group.id {
                case "gemini": "sparkle"
                case "3p": "sparkles"
                default: "square.stack.3d.up"
                }
                let pin = AccountQuotaSection.Pin(title: group.compactName, name: group.displayName,
                                                  symbol: symbol, tint: group.id == "3p" ? PopupLayout.plan : PopupLayout.accent,
                                                  isSelected: group.id == pinnedGroup, select: { onPin(group.id) })
                return .init(id: group.id, pin: pin, readings: group.displayBuckets.map {
                    .init(id: $0.id, label: $0.windowLabel, usedPercent: $0.remaining.map { 100 - $0 }, resetAt: $0.resetDate)
                })
            }
        case .models(let models):
            return [.init(id: "models", readings: models.map {
                .init(id: $0.id, label: $0.name, usedPercent: $0.remaining.map { 100 - $0 }, resetAt: $0.resetDate)
            })]
        case .empty:
            return [.window(nil, usedPercent: nil, resetAt: nil)]
        }
    }
}

extension AccountPlanBadge {
    init(antigravity plan: AntigravityPlan) {
        title = plan.title
        switch plan {
        case .ultra20x, .ultra: tone = .purple
        case .ultra5x: tone = .indigo
        case .pro, .plus: tone = .teal
        case .free, .other: tone = .secondary
        }
    }
}

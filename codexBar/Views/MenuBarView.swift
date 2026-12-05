import SwiftUI
import AppKit
import UserNotifications
import Combine
import UniformTypeIdentifiers

enum PopupSpacing {
    static let compact: CGFloat = 4
    static let regular: CGFloat = 8
    static let section: CGFloat = 12
    static let block: CGFloat = 16
}

private struct PopupChromeHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct MenuBarView: View {
    @Environment(\.popupArrowX) private var popupArrowX
    @Environment(\.popupAvailableHeight) private var popupAvailableHeight
    @Environment(\.popupIsVisible) private var popupIsVisible
    var liveUpdates = true
    var onAppearanceChange: (String) -> Void = { _ in }
    var onOpenNotificationSettings: (@escaping (Bool) -> Void) -> Void = { completion in completion(false) }
    @AppStorage("popupAppearance") private var popupAppearance = "system"
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var preferredScheme: ColorScheme? {
        popupAppearance == "dark" ? .dark : popupAppearance == "light" ? .light : nil
    }
    private var usesDarkAppearance: Bool { (preferredScheme ?? systemColorScheme) == .dark }
    @EnvironmentObject var store: TokenStore
    @EnvironmentObject var oauth: OAuthManager
    @EnvironmentObject var language: LanguageSettings
    @EnvironmentObject var refreshFrequency: RefreshFrequencySettings
    @EnvironmentObject var quotaDisplay: QuotaDisplaySettings
    @EnvironmentObject var taskCenter: TaskCenterService
    @EnvironmentObject var codexHookInstaller: CodexHookInstallerService
    @EnvironmentObject var appUpdater: AppUpdateService
    @ObservedObject var radar = CodexRadarService.shared
    @ObservedObject var antigravity = AntigravityStore.shared
    @ObservedObject var antigravityOAuth = AntigravityOAuthManager.shared
    @AppStorage(UsagePlatform.selectionKey) private var platform: UsagePlatform = .codex
    @State private var chromeHeight: CGFloat = 108
    @State private var isRefreshing = false
    @State private var refreshingAntigravity = false
    @State private var showError: String?
    @State private var showSuccess: String?
    @State private var now = Date()
    @State private var refreshingAccounts: Set<String> = []
    @State private var lastVisibleRefresh = Date()
    @State private var pendingAntigravityAddConfirmation = false
    @State private var pendingAntigravityJSONImport = false

    private var backupAccounts: [TokenAccount] {
        store.accounts.filter { !$0.isActive }.sorted {
            if $0.isAvailable != $1.isAvailable { return $0.isAvailable }
            if $0.tokenExpired != $1.tokenExpired { return !$0.tokenExpired }
            if $0.weeklyUsedPercent != $1.weeklyUsedPercent { return $0.weeklyUsedPercent < $1.weeklyUsedPercent }
            return $0.id < $1.id
        }
    }

    private var taskSectionHeight: CGFloat {
        let rows = min(taskCenter.displayRecords.count, 6)
        let notices: CGFloat = (codexHookInstaller.state.needsAction ? 56 : 0)
            + (taskCenter.snapshot.unreadableCount > 0 ? 24 : 0)
        return min(PopupLayout.activityHeight, max(160, 60 + CGFloat(rows) * 48 + notices))
    }

    private func accountSectionHeight(for count: Int) -> CGFloat {
        min(PopupLayout.activityHeight, count >= 3 ? 292 : count == 2 ? 256 : 190)
    }

    private var contentHeight: CGFloat {
        activityViewportHeight + insightsHeight + 1
    }

    private var contentBudget: CGFloat { max(0, popupAvailableHeight - chromeHeight - 1) }

    private var activityViewportHeight: CGFloat {
        let standardLimit = contentBudget * 0.55
        switch platform {
        case .codex:
            return min(standardLimit, max(taskSectionHeight, accountSectionHeight(for: store.accounts.count)))
        case .antigravity:
            let accounts = antigravity.orderedAccounts
            let extraRows = accounts.prefix(2).reduce(0) { total, account in
                total + max(0, (account.quota?.displayRows.count ?? 0) - 1)
            }
            let baseHeight: CGFloat = if accounts.count >= 3 {
                accounts.contains { ($0.quota?.displayRows.count ?? 0) > 1 } ? 292 : 256
            } else if accounts.count == 2 {
                min(292, 236 + CGFloat(extraRows) * 28)
            } else {
                accountSectionHeight(for: accounts.count)
            }
            let inlineLoginBonus: CGFloat = if pendingAntigravityJSONImport {
                172
            } else if antigravity.login.intent != nil || pendingAntigravityAddConfirmation {
                132
            } else {
                0
            }
            if inlineLoginBonus == 0 {
                return min(baseHeight, standardLimit)
            }
            let limit = max(standardLimit, contentBudget - PopupLayout.insightsHeight)
            return min(baseHeight + inlineLoginBonus, limit)
        }
    }

    private var insightsHeight: CGFloat {
        if platform == .antigravity { return min(275, max(0, contentBudget - activityViewportHeight)) }
        let rows = CodexRadarPresentation.matrix(from: radar.intelligence?.modelIQ).rows.count
        return CodexRadarQualityContent.panelHeight(
            rowCount: rows, isPartial: radar.intelligence?.isPartial == true,
            maximumHeight: min(275, max(0, contentBudget - activityViewportHeight)),
            hasTestWindow: radar.intelligence?.testWindow != nil
        )
    }

    private var availableCount: Int { store.accounts.filter(\.isAvailable).count }

    private var selectedLastUpdate: Date? {
        platform == .codex ? store.accounts.compactMap(\.lastChecked).max() : antigravity.fetchedAt
    }

    private var selectedRefreshing: Bool {
        platform == .codex ? isRefreshing : (refreshingAntigravity || antigravity.refreshing)
    }

    private var refreshHelpText: String {
        if let lastUpdate = selectedLastUpdate {
            return "\(L.refreshUsage) · \(relativeTime(lastUpdate))"
        }
        return L.refreshUsage
    }

    var body: some View {
        PopupGlassGroup { panel }
            // Glass may leave zero-alpha areas in the host backing store. A
            // minimal contour fill gives WindowServer a continuous input surface.
            .background { PopupGlassOutline(arrowX: popupArrowX).fill(.black.opacity(0.01)) }
            .contentShape(.interaction, PopupGlassOutline(arrowX: popupArrowX))
            .popupThemeWave(dark: usesDarkAppearance)
            .overlay {
                PopupGlassOutline(arrowX: popupArrowX)
                    .stroke(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08), .black.opacity(0.12), .white.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
            // Clip after the glass container has composited its surfaces.
            .clipShape(PopupGlassOutline(arrowX: popupArrowX))
            .shadow(color: .black.opacity(usesDarkAppearance ? 0.38 : 0.22), radius: 10, x: 0, y: 4)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if appUpdater.completedUpdate != nil || appUpdater.shouldShowUpdateRow {
                VStack(spacing: 8) {
                    if let completion = appUpdater.completedUpdate {
                        AppUpdateCompletedRow(completion: completion) { appUpdater.dismissCompletedUpdate() }
                    }
                    if appUpdater.shouldShowUpdateRow { AppUpdateRow(updater: appUpdater) }
                }
                .padding(.horizontal, PopupSpacing.section)
                .padding(.top, PopupSpacing.compact)
                .padding(.bottom, PopupSpacing.section)
            }
            Divider()
                .overlay { HeaderRefreshSweep(isRefreshing: selectedRefreshing) }
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    Group {
                        if platform == .codex {
                            TaskActivityListView(onOpenNotificationSettings: onOpenNotificationSettings, onInstallHooks: installCodexHooks)
                        } else {
                            AntigravityActivityView(account: antigravity.currentAccount?.identity, checkingAccount: antigravity.refreshing,
                                                    isSwitchingAccount: antigravity.login != .idle,
                                                    onOpenNotificationSettings: onOpenNotificationSettings)
                                .id(antigravity.verified)
                        }
                    }
                    .popupEntrance()
                    .frame(width: PopupLayout.columnWidth)
                    .clipped()
                    Divider().frame(width: 1)
                    Group {
                        if platform == .codex { accountSection }
                        else {
                            AntigravityPanel(
                                store: antigravity,
                                now: now,
                                visibleRefreshInterval: refreshFrequency.selection.visibleInterval,
                                pendingAddConfirmation: $pendingAntigravityAddConfirmation,
                                pendingJSONImport: $pendingAntigravityJSONImport,
                                onReauth: { reauthAntigravityAccount($0) },
                                onImportJSONText: { importAntigravityAccountsText($0) }
                            )
                        }
                    }
                    .popupEntrance(delay: 0.04)
                    .frame(width: PopupLayout.columnWidth)
                    .clipped()
                }
                .frame(height: activityViewportHeight, alignment: .top)
                .clipped()
                Divider()
                HStack(alignment: .top, spacing: 0) {
                    Group {
                        if platform == .codex { CodexRadarView(radar: radar, maximumHeight: insightsHeight) }
                        else { GeminiRadarView(maximumHeight: insightsHeight) }
                    }
                    .popupEntrance(delay: 0.08)
                    .frame(width: PopupLayout.columnWidth)
                    .clipped()
                    Divider().frame(width: 1)
                    TokenStatsView(service: platform == .codex ? .shared : .antigravity)
                        .popupEntrance(delay: 0.12)
                        .frame(width: PopupLayout.columnWidth)
                        .clipped()
                }.frame(height: insightsHeight, alignment: .top)
            }
            .frame(height: contentHeight)

            if let success = showSuccess {
                Divider()
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text(success)
                        .font(.caption)
                    Spacer()
                }
                .padding(.horizontal, PopupSpacing.section)
                .padding(.vertical, PopupSpacing.regular)
            }

            if let error = showError {
                Divider()
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.yellow)
                    Text(error)
                        .font(.caption)
                        .lineLimit(2)
                    Spacer()
                    Button {
                        showError = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .focusable(false)
                }
                .padding(.horizontal, PopupSpacing.section)
                .padding(.vertical, PopupSpacing.regular)
            }

            Divider()

            // 底部操作栏
            HStack(alignment: .center, spacing: 0) {
                if platform == .codex {
                    HStack(spacing: PopupSpacing.regular) {
                        Button {
                            showError = nil
                            oauth.startOAuth { result in
                                switch result {
                                case .success(let tokens):
                                    let account = AccountBuilder.build(from: tokens)
                                    do {
                                        let key = try store.commitOAuthAccount(account)
                                        Task { await WhamService.shared.refreshOne(key: key, store: store, forceSubscriptionRefresh: true) }
                                    } catch {
                                        showError = error.localizedDescription
                                    }
                                case .failure(let error):
                                    if case OAuthError.cancelled = error { break }
                                    showError = error.localizedDescription
                                }
                        }
                    } label: {
                        Label(oauth.isAuthorizing ? (L.zh ? "重新授权" : "Restart sign-in") : (L.zh ? "添加" : "Add"), systemImage: "person.badge.key")
                            .font(.system(size: 12))
                            .frame(height: 18, alignment: .center)
                    }
                        .buttonStyle(.borderless)
                        .focusable(false)
                        .help(oauth.isAuthorizing ? (L.zh ? "结束上一轮授权并打开新的授权网页" : "End the previous attempt and open a new sign-in page") : L.addAccount)

                        if oauth.isAuthorizing {
                            Button {
                                oauth.cancelOAuth()
                                showError = nil
                            } label: {
                                Label(L.zh ? "取消授权" : "Cancel sign-in", systemImage: "xmark.circle")
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.borderless).focusable(false)
                            .help(L.zh ? "关闭授权网页后，可在这里取消等待" : "Cancel the pending attempt after closing the browser page")
                        }

                        Button {
                            importAccounts()
                        } label: {
                            Label(L.zh ? "导入" : "Import", systemImage: "doc.badge.plus")
                                .font(.system(size: 12))
                                .frame(height: 18, alignment: .center)
                        }
                        .buttonStyle(.borderless)
                        .focusable(false)
                        .help(L.importAccount)
                    }
                    Divider().frame(height: 14).padding(.horizontal, 12)
                } else {
                    let isAntigravitySigningIn = antigravityOAuth.isAuthorizing || antigravity.login.intent != nil
                    HStack(spacing: PopupSpacing.regular) {
                        Button {
                            addAntigravityAccount()
                        } label: {
                            Label(antigravityOAuth.isAuthorizing
                                  ? (L.zh ? "重新授权" : "Restart sign-in")
                                  : (antigravity.login.intent != nil
                                     ? (L.zh ? "登录中…" : "Signing in…")
                                     : (L.zh ? "添加" : "Add")),
                                  systemImage: "person.badge.key")
                                .font(.system(size: 12))
                                .frame(height: 18, alignment: .center)
                        }
                        .buttonStyle(.borderless)
                        .focusable(false)
                        .disabled(antigravity.login != .idle)
                        .accessibilityLabel(L.zh ? "添加 Google 账号" : "Add Google account")
                        .help(antigravityOAuth.isAuthorizing
                              ? (L.zh ? "结束上一轮授权并打开新的 Google 授权网页" : "End the previous attempt and open a new Google sign-in page")
                              : (L.zh ? "通过浏览器登录 Google 账号" : "Sign in with a Google account in your browser"))

                        if isAntigravitySigningIn {
                            Button {
                                if antigravityOAuth.isAuthorizing {
                                    antigravityOAuth.cancelOAuth()
                                } else {
                                    antigravity.cancel()
                                }
                                showError = nil
                            } label: {
                                Label(L.zh ? "取消登录" : "Cancel sign-in", systemImage: "xmark.circle")
                                    .font(.system(size: 11))
                            }
                            .buttonStyle(.borderless).focusable(false)
                            .help(L.zh ? "取消当前 Google 登录流程" : "Cancel the current Google sign-in flow")
                        }

                        FooterMenuButton(
                            title: L.zh ? "导入" : "Import",
                            systemImage: "doc.badge.plus",
                            items: [
                                .init(title: L.zh ? "选择 JSON 文件…" : "Choose JSON File…") {
                                    importAntigravityAccounts()
                                },
                                .init(title: L.zh ? "粘贴 JSON 内容…" : "Paste JSON…") {
                                    showError = nil
                                    showSuccess = nil
                                    pendingAntigravityAddConfirmation = false
                                    pendingAntigravityJSONImport = true
                                },
                            ]
                        )
                        .disabled(antigravity.login != .idle)
                        .help(L.zh ? "导入 Antigravity Tools 账号 JSON（文件或粘贴）" : "Import Antigravity Tools account JSON (file or paste)")
                    }
                    Divider().frame(height: 14).padding(.horizontal, 12)
                }

                PopupSegmentedChoice(choices: ["zh", "en"], selection: Binding(
                    get: { language.identity }, set: { language.selectChinese($0 == "zh") }
                ), minimumWidth: 32, text: { $0 == "zh" ? "中" : "EN" },
                   accessibleName: { $0 == "zh" ? "中文" : "English" })

                Spacer(minLength: PopupSpacing.regular)

                HStack(spacing: PopupSpacing.regular) {
                    Button {
                        refreshFrequency.cycle()
                        lastVisibleRefresh = .distantPast
                    } label: {
                        HStack(alignment: .center, spacing: 2) {
                            Image(systemName: "timer")
                                .font(.system(size: 11))
                            Text(refreshFrequency.buttonLabel)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .frame(height: 18, alignment: .center)
                    }
                    .buttonStyle(.borderless)
                    .focusable(false)
                    .help(refreshFrequency.helpText)

                    Button {
                        quotaDisplay.toggleAmountMode()
                    } label: {
                        Text(quotaDisplay.amountMode.shortLabel)
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(height: 18, alignment: .center)
                    }
                    .buttonStyle(.borderless)
                    .focusable(false)
                    .help(quotaDisplay.amountHelpText)

                    Button {
                        quotaDisplay.toggleStatusLights()
                    } label: {
                        StatusLightsToggleIcon(isOn: quotaDisplay.showStatusLights)
                            .frame(width: 22, height: 18, alignment: .center)
                    }
                    .buttonStyle(.borderless)
                    .focusable(false)
                    .help(quotaDisplay.statusLightsHelpText)

                }
                .padding(.horizontal, PopupSpacing.regular)
                .padding(.vertical, PopupSpacing.compact)
                .popupGlass()

                Spacer().frame(width: 12)

                HStack(spacing: PopupSpacing.regular) {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) {
                            popupAppearance = usesDarkAppearance ? "light" : "dark"
                        }
                    } label: {
                        Image(systemName: usesDarkAppearance ? "sun.max" : "moon")
                            .font(.system(size: 12)).frame(width: 18, height: 18)
                            .contentTransition(.symbolEffect(.replace))
                            .rotation3DEffect(.degrees(reduceMotion ? 0 : usesDarkAppearance ? -180 : 0), axis: (x: 0, y: 1, z: 0))
                    }
                    .popupGlassButton(iconOnly: true)
                    .anchorPreference(key: PopupThemeOriginKey.self, value: .bounds) { $0 }
                    .help(usesDarkAppearance ? (L.zh ? "切换日间模式" : "Use light appearance") : (L.zh ? "切换夜间模式" : "Use dark appearance"))

                    Divider().frame(height: 14).padding(.horizontal, 2)
                    Button {
                        AppQuitConfirmation.request()
                    } label: {
                        Image(systemName: "power")
                            .font(.system(size: 12))
                            .frame(width: 26, height: 26, alignment: .center)
                    }
                    .buttonStyle(.borderless)
                    .focusable(false)
                    .help(L.quit)
                }
            }
            .padding(.horizontal, PopupSpacing.section)
            .padding(.vertical, PopupSpacing.regular)

        }
        .frame(width: PopupLayout.width)
        .padding(.top, popupArrowX == nil ? 0 : PopupGlassOutline.arrowHeight)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: PopupChromeHeightKey.self, value: max(0, geometry.size.height - contentHeight))
            }
        }
        .onPreferenceChange(PopupChromeHeightKey.self) { height in
            if height > 0, abs(height - chromeHeight) > 0.5 { chromeHeight = height }
        }
        // One continuous backing avoids dark header/footer bands against the content.
        .background {
            PopupGlassOutline(arrowX: popupArrowX)
                .fill(PopupLayout.background.opacity(usesDarkAppearance ? 0.64 : 0.72))
        }
        .popupGlass(radius: 20, arrowX: popupArrowX)
        .accentColor(PopupLayout.accent)
        .environment(\.popupLiveUpdates, liveUpdates)
        .preferredColorScheme(preferredScheme)
        .onChange(of: popupAppearance) { _, appearance in onAppearanceChange(appearance) }
        .onChange(of: platform) { _, _ in
            showError = nil
            showSuccess = nil
            pendingAntigravityAddConfirmation = false
            pendingAntigravityJSONImport = false
        }
        .onChange(of: antigravity.login) { _, stage in
            if stage != .idle {
                pendingAntigravityAddConfirmation = false
                pendingAntigravityJSONImport = false
            }
        }
        .focusEffectDisabled()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            taskCenter.notificationService.refreshAuthorizationStatus()
        }
        .onChange(of: popupIsVisible) { _, visible in
            guard !visible else { return }
            pendingAntigravityAddConfirmation = false
            pendingAntigravityJSONImport = false
            showError = nil
            showSuccess = nil
        }
        .task(id: popupIsVisible) {
            guard liveUpdates, popupIsVisible else { return }
            let start = Date()
            now = start
            taskCenter.notificationService.refreshAuthorizationStatus()
            lastVisibleRefresh = start
            if platform == .antigravity {
                TokenStatsService.antigravity.refreshIfNeeded()
            } else {
                TokenStatsService.shared.refreshIfNeeded()
            }
            // Auth already has a directory watcher; hooks are checked by their
            // app-level timer. Opening the UI should not reread either file.
            Task { await appUpdater.checkForUpdates(silent: true) }
            while !Task.isCancelled {
                let sleepSeconds = max(5, min(60, Int(refreshFrequency.selection.visibleInterval)))
                try? await Task.sleep(for: .seconds(sleepSeconds))
                guard !Task.isCancelled else { break }
                let tickDate = Date()
                now = tickDate
                if platform == .antigravity {
                    if tickDate.timeIntervalSince(lastVisibleRefresh) >= refreshFrequency.selection.visibleInterval {
                        lastVisibleRefresh = tickDate
                        TokenStatsService.antigravity.refreshIfNeeded()
                        Task { await antigravity.refresh(discoverIfEmpty: true, minimumInterval: refreshFrequency.selection.visibleInterval) }
                    }
                    continue
                }
                guard let active = store.accounts.first(where: { $0.isActive }),
                      !active.weeklyExhausted else { continue }
                guard tickDate.timeIntervalSince(lastVisibleRefresh) >= refreshFrequency.selection.visibleInterval else { continue }
                lastVisibleRefresh = tickDate
                Task {
                    await refreshAccount(active)
                    store.markActiveAccount()
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().interpolation(.high)
                    .scaledToFit().frame(width: 28, height: 28)
                    .accessibilityHidden(true)
                Text("codex-bar").font(.system(size: 17, weight: .medium))
            }
            Text(appUpdater.currentVersionDisplay).font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            if platform == .antigravity {
                antigravityAccountLabel
            } else {
                CodexResetWindowTipView()
                if selectedRefreshing {
                    Text(L.refreshing).font(.system(size: 11)).foregroundStyle(.secondary)
                } else if let checked = selectedLastUpdate {
                    Circle().fill(CodexStatusPalette.ok).frame(width: 6, height: 6)
                    Text(relativeTime(checked)).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            PopupSegmentedChoice(choices: UsagePlatform.allCases, selection: $platform, minimumWidth: 54,
                                 text: { $0.name }, accessibleName: { L.zh ? "查看 \($0.name)" : "View \($0.name)" })
            Button { Task { await refresh() } } label: {
                HeaderRefreshGlyph(isRefreshing: selectedRefreshing)
            }
            .popupGlassButton(iconOnly: true, busy: selectedRefreshing)
            .disabled(selectedRefreshing).help(refreshHelpText)
            .accessibilityLabel(L.refreshUsage)
            .accessibilityValue(selectedRefreshing ? L.refreshing : "")
        }
        .padding(.horizontal, 16).frame(height: 48)
    }

    private var antigravityAccountLabel: some View {
        let account = antigravity.login == .idle ? antigravity.currentAccount : nil
        let label: String
        if case .switching = antigravity.login {
            label = L.zh ? "正在切换账号" : "Switching accounts"
        } else if antigravity.login.intent != nil {
            label = L.zh ? "正在核对登录" : "Checking sign-in"
        } else if let account {
            label = L.zh ? "当前 \(account.displayName)" : "Current \(account.displayName)"
        } else {
            label = L.zh ? "账号待确认" : "Account unconfirmed"
        }
        return Text(label)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help(account?.email ?? label)
    }

    private var accountSection: some View {
        PopupSection(title: L.zh ? "Codex 额度" : "Codex quota", spacing: 8) {
            Spacer()
            AccountAvailabilitySummary(available: availableCount, unavailable: store.accounts.count - availableCount)
        } content: {
            if store.accounts.isEmpty {
                AccountEmptyState(hint: L.addAccountHint)
            } else {
                if let current = store.accounts.first(where: \.isActive) { accountRow(current) }
                if store.accounts.count <= 2 || (store.accounts.count == 3 && accountSectionHeight(for: store.accounts.count) >= 290) {
                    VStack(spacing: 7) {
                        ForEach(backupAccounts) { account in accountRow(account) }
                    }
                } else {
                    AccountPoolScrollView(accountCount: backupAccounts.count) {
                        LazyVStack(spacing: 7) {
                            ForEach(backupAccounts) { account in accountRow(account) }
                        }
                    }.frame(maxHeight: .infinity)
                }
            }
        }
        .background(Color.clear)
    }

    private func accountRow(_ account: TokenAccount) -> AccountCard {
        AccountCard.codex(account: account, isActive: account.isActive, now: now,
                       isRefreshing: refreshingAccounts.contains(account.id), showsDetails: store.accounts.count <= 2, compactPool: store.accounts.count >= 3) {
            activateAccount(account)
        } onRefresh: { Task { await refreshAccount(account) } }
          onReauth: { reauthAccount(account) }
          onDelete: { store.remove(account) }
    }

    private func relativeTime(_ date: Date) -> String {
        let seconds = Int(now.timeIntervalSince(date))
        if seconds < 60 { return L.justUpdated }
        if seconds < 3600 { return L.minutesAgo(seconds / 60) }
        return L.hoursAgo(seconds / 3600)
    }

    private func activateAccount(_ account: TokenAccount) {
        guard let key = store.key(for: account) else {
            showError = TokenStoreError.invalidAccount.localizedDescription
            return
        }
        let current = store.account(for: key) ?? account
        // team/SSO 账号导入时常无 id_token。直接激活会写空 id_token 到 auth.json，
        // Codex 报 "invalid ID token format"。先用 refresh_token 补一个 id_token 再激活。
        if current.idToken.isEmpty,
           RefreshService.shared.canRefreshWithoutUserInteraction(current) {
            Task {
                let result = await RefreshService.shared.refreshAndPersist(key: key, store: store)
                if result == .refreshed || result == .superseded,
                   let updated = store.account(for: key), !updated.idToken.isEmpty {
                    performActivate(key)
                } else {
                    showError = L.cannotActivateNoIdToken
                }
            }
            return
        }
        guard !current.idToken.isEmpty else {
            showError = L.cannotActivateNoIdToken
            return
        }
        performActivate(key)
    }

    private func performActivate(_ key: AccountKey) {
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier == "com.openai.codex"
        }

        // Codex 没跑：直接切，不打扰
        guard !running.isEmpty else {
            do { try store.activate(key) }
            catch { showError = error.localizedDescription }
            return
        }

        // Codex 在跑：给两种切换方式
        // - 仅切换：只写 auth.json，不退 Codex（不中断任务；Codex 下次重读 auth 才生效）
        // - 切换并重启：写 auth.json + 强退重开 Codex（立即生效，但中断进行中的任务）
        let alert = NSAlert()
        alert.messageText = L.switchModeTitle
        alert.informativeText = L.switchModeInfo
        alert.addButton(withTitle: L.switchOnly)         // .alertFirstButtonReturn
        alert.addButton(withTitle: L.switchAndRestart)   // .alertSecondButtonReturn
        alert.addButton(withTitle: L.cancel)             // .alertThirdButtonReturn
        let resp = PopupModalPresenter.run { alert.runModal() }
        guard resp != .alertThirdButtonReturn else { return }

        do {
            try store.activate(key)
        } catch {
            showError = error.localizedDescription
            return
        }
        if resp == .alertSecondButtonReturn {
            forceQuitCodexAndReopen(running)
        }
    }

    private func installCodexHooks() {
        let alert = NSAlert()
        alert.messageText = L.codexHookInstallConfirmTitle
        alert.informativeText = L.codexHookInstallConfirmInfo(codexHookInstaller.hooksURL.path)
        alert.addButton(withTitle: L.codexHookInstallConfirmButton)
        alert.addButton(withTitle: L.cancel)
        guard PopupModalPresenter.run({ alert.runModal() }) == .alertFirstButtonReturn else { return }

        do {
            try codexHookInstaller.install()
            showSuccess = L.codexHookInstallSuccess
            showError = nil
        } catch {
            showError = L.codexHookInstallFailed(error.localizedDescription)
            showSuccess = nil
        }
    }

    private func forceQuitCodexAndReopen(_ running: [NSRunningApplication]) {
        let ws = NSWorkspace.shared

        guard let url = ws.urlForApplication(withBundleIdentifier: "com.openai.codex") else {
            running.forEach { $0.forceTerminate() }
            return
        }
        var observer: NSObjectProtocol?
        observer = ws.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == "com.openai.codex" else { return }
            ws.notificationCenter.removeObserver(observer!)
            ws.open(url)
        }

        running.forEach { $0.forceTerminate() }
    }

    private func refresh() async {
        if platform == .antigravity {
            guard !refreshingAntigravity else { return }
            refreshingAntigravity = true
            defer { refreshingAntigravity = false }
            Task { await GeminiRadarService.shared.refresh() }
            TokenStatsService.antigravity.refresh()
            if case .waiting = antigravity.login {
                await antigravity.checkDesktop(interactive: true)
            }
            await antigravity.refresh(force: true, desktopMode: .onCLIFailure, discoverIfEmpty: true)
            return
        }
        let accountIDs = Set(store.accounts.map(\.id))
        isRefreshing = true
        refreshingAccounts.formUnion(accountIDs)

        TokenStatsService.shared.refresh()
        async let radarRefresh: Void = CodexRadarService.shared.refresh()
        async let updateCheck: Void = appUpdater.checkForUpdates(silent: true)
        await RefreshService.shared.refreshExpiring(store: store)
        await WhamService.shared.refreshAll(store: store, forceSubscriptionRefresh: true)
        await radarRefresh
        await updateCheck
        lastVisibleRefresh = Date()
        isRefreshing = false
        refreshingAccounts.subtract(accountIDs)
    }

    private func importAccounts() {
        guard let url = selectAccountExport(message: L.importAccount),
              let data = try? Data(contentsOf: url) else { return }
        do {
            let accounts = try AccountImporter.parse(data)
            let importedKeys = try accounts.map { try store.upsertImportedAccount($0) }
            showSuccess = L.importedCount(accounts.count)
            Task {
                await withTaskGroup(of: Void.self) { group in
                    for key in importedKeys {
                        group.addTask { @MainActor in
                            await WhamService.shared.refreshOne(key: key, store: store)
                        }
                    }
                }
            }
        } catch {
            showError = error.localizedDescription
        }
    }

    private func importAntigravityAccounts() {
        guard let url = selectAccountExport(message: L.zh ? "选择 Antigravity 账号 JSON 文件" : "Choose an Antigravity account JSON file"),
              let data = try? Data(contentsOf: url) else { return }
        if let error = commitImportedAntigravityData(data) {
            showError = error
        }
    }

    private func importAntigravityAccountsText(_ text: String) -> String? {
        let data = Data(text.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
        return commitImportedAntigravityData(data)
    }

    private func commitImportedAntigravityData(_ data: Data) -> String? {
        do {
            let count = try antigravity.importAccounts(data)
            showError = nil
            showSuccess = count > 0
                ? L.importedCount(count)
                : (L.zh ? "已更新已有账号凭证" : "Updated existing account credentials")
            Task { await antigravity.refresh(force: true) }
            return nil
        } catch {
            showSuccess = nil
            return error.localizedDescription
        }
    }

    private func addAntigravityAccount() {
        showError = nil
        showSuccess = nil
        if antigravity.hasOAuthConfiguration {
            startAntigravityOAuth()
            return
        }
        if antigravity.currentAccount != nil {
            pendingAntigravityAddConfirmation = true
            return
        }
        Task {
            await antigravity.begin(.add, onAccessibilityRequired: AntigravityAccessibilityPrompt.show(resuming:))
        }
    }

    private func startAntigravityOAuth(replacing expected: AntigravityLoginIdentity? = nil) {
        showError = nil
        showSuccess = nil
        antigravityOAuth.startOAuth(replacing: expected?.email) { result in
            switch result {
            case .success(let tokens):
                do {
                    let identity = try antigravity.commitOAuthAccount(tokens, replacing: expected)
                    showError = nil
                    showSuccess = L.zh ? "已保存账号 \(identity.email)" : "Saved \(identity.email)"
                    Task { await antigravity.refreshAccount(identity) }
                } catch {
                    showSuccess = nil
                    showError = error.localizedDescription
                }
            case .failure(let error):
                if case AntigravityOAuthError.cancelled = error { break }
                showSuccess = nil
                showError = error.localizedDescription
            }
        }
    }

    private func reauthAntigravityAccount(_ account: AntigravityAccount) {
        if antigravity.hasOAuthConfiguration {
            startAntigravityOAuth(replacing: account.identity)
            return
        }
        Task {
            await antigravity.begin(.activate(account.identity),
                                    onAccessibilityRequired: AntigravityAccessibilityPrompt.show(resuming:))
        }
    }

    private func selectAccountExport(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = message
        return PopupModalPresenter.run { panel.runModal() } == .OK ? panel.url : nil
    }

    private func refreshAccount(_ account: TokenAccount) async {
        let accountID = account.id
        refreshingAccounts.insert(accountID)
        defer { refreshingAccounts.remove(accountID) }

        guard let key = store.key(for: account) else { return }
        RefreshService.shared.syncActiveFromAuthJson(store: store)
        if let current = store.account(for: key), RefreshService.shared.needsRefresh(current) {
            _ = await RefreshService.shared.refreshAndPersist(key: key, store: store)
        }
        await WhamService.shared.refreshOne(key: key, store: store)
    }

    private func reauthAccount(_ account: TokenAccount) {
        guard let key = store.key(for: account) else {
            showError = TokenStoreError.invalidAccount.localizedDescription
            return
        }
        let current = store.account(for: key) ?? account
        // Codex owns the active account's rolling refresh token. Never rotate it here or the
        // two processes can consume the same generation and revoke the newly authorized session.
        // Only inactive accounts are eligible for silent recovery.
        if RefreshService.shared.canRefreshWithoutUserInteraction(current) {
            Task {
                switch await RefreshService.shared.refreshAndPersist(key: key, store: store) {
                case .refreshed, .superseded:
                    await WhamService.shared.refreshOne(key: key, store: store)
                case .needsReauthorization:
                    startReauthOAuth(replacing: key)
                case .transientFailure:
                    showError = L.tokenRefreshFailed
                case .missing:
                    break
                }
            }
            return
        }
        startReauthOAuth(replacing: key)
    }

    private func startReauthOAuth(replacing key: AccountKey) {
        showError = nil
        oauth.startOAuth { result in
            switch result {
            case .success(let tokens):
                let authorized = AccountBuilder.build(from: tokens)
                do {
                    let committedKey = try store.commitOAuthAccount(authorized, replacing: key)
                    Task { await WhamService.shared.refreshOne(key: committedKey, store: store) }
                } catch {
                    showError = error.localizedDescription
                }
            case .failure(let error):
                if case OAuthError.cancelled = error { break }
                showError = error.localizedDescription
            }
        }
    }
}

private struct AppUpdateRow: View {
    @EnvironmentObject private var language: LanguageSettings
    @ObservedObject var updater: AppUpdateService

    var body: some View {
        let _ = language.identity
        AppUpdateStatusCard(
            content: .state(updater.state, progress: updater.downloadProgress),
            onPrimary: {
                Task { @MainActor in
                    if case .readyToInstall = updater.state {
                        await updater.installDownloadedUpdate()
                    } else {
                        await updater.downloadLatest()
                    }
                }
            }
        )
    }
}

private struct AppUpdateCompletedRow: View {
    @EnvironmentObject private var language: LanguageSettings
    let completion: AppUpdateCompletion
    let dismiss: () -> Void

    var body: some View {
        let _ = language.identity
        AppUpdateStatusCard(content: .completed(completion), onDismiss: dismiss)
    }
}

@MainActor
private final class FooterMenuAction: NSObject {
    private let handler: @MainActor () -> Void

    init(handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    @objc func invoke(_ sender: Any?) {
        handler()
    }
}

private struct FooterMenuAnchorView: NSViewRepresentable {
    let onResolve: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { onResolve(view) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { onResolve(nsView) }
    }
}

private struct FooterMenuButton: View {
    struct Item {
        let title: String
        let action: @MainActor () -> Void
    }

    let title: String
    let systemImage: String
    let items: [Item]
    @State private var anchorView: NSView?

    var body: some View {
        Button(action: showMenu) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 12))
                .frame(height: 18, alignment: .center)
        }
        .buttonStyle(.borderless)
        .focusable(false)
        .background {
            FooterMenuAnchorView { view in
                if anchorView !== view { anchorView = view }
            }
            .allowsHitTesting(false)
        }
    }

    private func showMenu() {
        guard let anchorView else { return }
        let menu = NSMenu()
        for entry in items {
            let target = FooterMenuAction(handler: entry.action)
            let menuItem = NSMenuItem(title: entry.title, action: #selector(FooterMenuAction.invoke(_:)), keyEquivalent: "")
            menuItem.target = target
            menuItem.representedObject = target
            menu.addItem(menuItem)
        }
        let origin = NSPoint(x: 0, y: anchorView.isFlipped ? anchorView.bounds.maxY + 4 : -4)
        menu.popUp(positioning: nil, at: origin, in: anchorView)
    }
}

private struct StatusLightsToggleIcon: View {
    let isOn: Bool

    var body: some View {
        HStack(spacing: 2.2) {
            light(.red, active: isOn)
            light(.yellow, active: isOn)
            light(.green, active: isOn)
        }
        .opacity(isOn ? 1 : 0.45)
    }

    private func light(_ color: Color, active: Bool) -> some View {
        Circle()
            .fill(active ? color : Color.secondary.opacity(0.45))
            .frame(width: 5.2, height: 5.2)
    }
}

struct CodexHookSetupRow: View {
    let state: CodexHookInstallState
    let installAction: () -> Void

    private var title: String {
        switch state {
        case .needsUpdate:
            return L.codexHookUpdateTitle
        case .error:
            return L.codexHookErrorTitle
        case .checking, .missing, .installed:
            return L.codexHookSetupTitle
        }
    }

    private var buttonTitle: String {
        state == .needsUpdate ? L.codexHookUpdateButton : L.codexHookInstallButton
    }

    var body: some View {
        HStack(alignment: .top, spacing: PopupSpacing.regular) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.orange)
                .frame(width: 18, height: 18)

            VStack(alignment: .leading, spacing: PopupSpacing.compact) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)

                Text(L.codexHookSetupDetail)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: PopupSpacing.regular)

            Button(action: installAction) {
                Text(buttonTitle)
                    .font(.system(size: 10, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .focusable(false)
            .foregroundColor(.accentColor)
        }
        .padding(.horizontal, PopupSpacing.section)
        .padding(.vertical, PopupSpacing.regular)
    }
}

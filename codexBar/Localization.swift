import Combine
import Foundation

@MainActor
final class LanguageSettings: ObservableObject {
    static let shared = LanguageSettings()

    @Published private(set) var override: Bool

    private init() {
        override = L.languageOverride ?? L.systemIsChinese
        L.languageOverride = override
    }

    var identity: String {
        override ? "zh" : "en"
    }

    var buttonLabel: String {
        override ? "中" : "EN"
    }

    var switchLanguageHelp: String {
        L.zh ? "切换语言" : "Switch Language"
    }

    func cycle() {
        selectChinese(!override)
    }

    func selectChinese(_ selected: Bool) {
        guard override != selected else { return }
        L.languageOverride = selected
        override = selected
    }
}

/// Bilingual string helper — detects system language at runtime, with user override.
enum L {
    nonisolated static let languageKey = "languageOverride"

    /// nil only appears for legacy preferences; UI always stores a concrete language.
    nonisolated static var languageOverride: Bool? {
        get {
            let d = UserDefaults.standard
            guard d.object(forKey: L.languageKey) != nil else { return nil }
            return d.bool(forKey: L.languageKey)
        }
        set {
            if let v = newValue {
                UserDefaults.standard.set(v, forKey: L.languageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: L.languageKey)
            }
        }
    }

    nonisolated static var zh: Bool {
        if let override = languageOverride { return override }
        return systemIsChinese
    }

    nonisolated static var systemIsChinese: Bool {
        let lang = Locale.current.language.languageCode?.identifier ?? ""
        return lang.hasPrefix("zh")
    }

    // MARK: - Status Bar
    static var codexHookTooltipNeedsInstall: String {
        zh ? "需要安装并信任 Codex 钩子，红绿灯才能显示当前会话状态" : "Install and trust Codex hooks to show live conversation status"
    }
    static var codexHookSetupBadge: String { zh ? "钩子未装" : "Hooks" }
    static var codexHookSetupTitle: String {
        zh ? "安装并信任 Codex 钩子" : "Install and trust Codex hooks"
    }
    static var codexHookUpdateTitle: String {
        zh ? "更新 Codex 钩子" : "Update Codex hooks"
    }
    static var codexHookErrorTitle: String {
        zh ? "Codex 钩子配置异常" : "Codex hook config issue"
    }
    static var codexHookSetupDetail: String {
        zh
            ? "红绿灯需要通过 Codex hooks 获取当前会话的运行和就绪状态。安装后，Codex 提示时请信任这个 hook。"
            : "Traffic lights use Codex hooks to read running and ready states. After installing, trust this hook when Codex asks."
    }
    static var codexHookInstallButton: String { zh ? "安装钩子" : "Install Hooks" }
    static var codexHookUpdateButton: String { zh ? "更新钩子" : "Update Hooks" }
    static var codexHookInstallConfirmTitle: String {
        zh ? "安装 codex-bar 钩子？" : "Install codex-bar hooks?"
    }
    static func codexHookInstallConfirmInfo(_ path: String) -> String {
        zh
            ? "将备份并合并写入 \(path)。Codex 下次提示信任 hook 时，请选择信任。"
            : "This will back up and merge changes into \(path). When Codex asks to trust the hook, choose trust."
    }
    static var codexHookInstallConfirmButton: String { zh ? "安装" : "Install" }
    static var codexHookInstallSuccess: String {
        zh ? "Codex 钩子已安装；Codex 提示时请信任 hook" : "Codex hooks installed; trust the hook when Codex asks"
    }
    static func codexHookInstallFailed(_ reason: String) -> String {
        zh ? "Codex 钩子安装失败：\(reason)" : "Failed to install Codex hooks: \(reason)"
    }
    static var codexHookScriptMissing: String {
        zh ? "找不到随 App 打包的 hook 脚本" : "Bundled hook script is missing"
    }
    static var codexHookInvalidConfig: String {
        zh ? "hooks.json 不是有效的对象格式" : "hooks.json is not a valid object"
    }

    // MARK: - Task Activity
    static func taskAttentionBanner(count: Int, projectName: String) -> String {
        if count == 1 {
            return zh ? "\(projectName) 需要你处理" : "\(projectName) needs you"
        }
        return zh ? "\(count) 个任务需要处理" : "\(count) tasks need you"
    }
    static var taskAttentionOpenCodexHint: String {
        zh ? "直接打开 Codex" : "Opens Codex directly"
    }
    static var taskAttentionEnableNotifications: String {
        zh ? "启用待处理通知" : "Enable attention notifications"
    }
    static var taskAttentionNotificationPermissionDenied: String {
        zh
            ? "通知未启用。请在系统设置中允许绿色图标的 codex-bar 发送通知。"
            : "Notifications are off. In System Settings, allow notifications for codex-bar with the green icon."
    }
    static var taskAttentionNotificationTitle: String { zh ? "Codex 需要处理" : "Codex needs attention" }
    static var taskCompletedNotificationTitle: String { zh ? "Codex 任务已完成" : "Codex task completed" }
    static var taskCompletedNotificationBody: String {
        zh ? "任务已完成，点按查看结果。" : "The task is complete. Click to review the result."
    }
    static var taskAttentionNotificationBody: String {
        zh ? "任务需要你处理，点按前往 Codex。" : "The task needs your attention. Click to open Codex."
    }
    static var taskPermissionNotificationTitle: String { zh ? "Codex 等待授权" : "Codex is waiting for approval" }
    static var taskPermissionNotificationBody: String {
        zh ? "Codex 正在等待你批准操作，点按前往处理。" : "Codex is waiting for your approval. Click to respond."
    }
    static var taskInputNotificationTitle: String { zh ? "Codex 等待回复" : "Codex is waiting for a reply" }
    static var taskInputNotificationBody: String {
        zh ? "Codex 需要你的输入才能继续，点按前往回复。" : "Codex needs your input to continue. Click to reply."
    }

    static func taskStatusSummary(needsAttention: Int, running: Int) -> String {
        guard needsAttention > 0 || running > 0 else {
            return zh ? "暂无运行中的任务" : "No tasks are running"
        }
        if zh {
            return "\(needsAttention) 个待处理 · \(running) 个运行中"
        }
        let attention = needsAttention == 1 ? "1 needs attention" : "\(needsAttention) need attention"
        return "\(attention) · \(running) running"
    }

    static func taskStatusPhase(_ phase: TaskActivityPhase) -> String {
        switch phase {
        case .connecting: return zh ? "连接中" : "Connecting"
        case .processing: return zh ? "处理中" : "Processing"
        case .compacting: return zh ? "压缩上下文" : "Compacting context"
        case .awaitingPermission: return zh ? "等待权限" : "Awaiting permission"
        case .waitingInput: return zh ? "等待输入" : "Waiting for input"
        }
    }

    // MARK: - MenuBarView
    static var noAccounts: String      { zh ? "还没有账号"          : "No Accounts" }
    static var addAccountHint: String  { zh ? "点击下方授权账号"      : "Authorize an account below" }
    static var refreshUsage: String    { zh ? "刷新用量"            : "Refresh Usage" }
    static func refreshFrequencyHelp(_ detail: String) -> String {
        zh ? "额度刷新频率：\(detail)" : "Quota refresh frequency: \(detail)"
    }
    static var quotaAmountUsed: String { zh ? "已用额度" : "Used quota" }
    static var quotaAmountRemaining: String { zh ? "剩余额度" : "Remaining quota" }
    static var quotaAmountUsedShort: String { zh ? "已用" : "Used" }
    static var quotaAmountRemainingShort: String { zh ? "剩余" : "Left" }
    static func quotaAmountModeHelp(_ detail: String) -> String {
        zh ? "额度口径：\(detail)" : "Quota metric: \(detail)"
    }
    static var statusLightsVisible: String { zh ? "显示" : "Shown" }
    static var statusLightsHidden: String { zh ? "隐藏" : "Hidden" }
    static func statusLightsDisplayHelp(_ detail: String) -> String {
        zh ? "顶部红绿灯：\(detail)" : "Menu bar status lights: \(detail)"
    }
    static var resetCreditsAvailable: String { zh ? "可用重置次数" : "Available resets" }
    static func resetCreditsCount(_ n: Int) -> String {
        if zh { return "\(n) 次" }
        return n == 1 ? "1 reset" : "\(n) resets"
    }
    static var resetCreditsUnknown: String { "--" }
    static var resetCreditsHelp: String {
        zh
            ? "官方 banked Codex rate-limit reset 次数；会额外查询重置机会到期时间，临近 3 天时提示。"
            : "Official banked Codex rate-limit resets. The app also checks reset-credit expiration and warns within 3 days."
    }
    static func resetCreditsExpiresAt(_ time: String) -> String {
        zh ? "重置机会到期：\(time)" : "Reset credits expire: \(time)"
    }
    static var resetCreditsExpiresAtHelp: String {
        zh ? "官方重置机会到期时间。" : "Official reset-credit expiration time."
    }
    static var addAccount: String      { zh ? "授权账号"            : "Authorize Account" }
    static var importAccount: String   { zh ? "导入账号 JSON"       : "Import Accounts JSON" }
    static func importedCount(_ n: Int) -> String {
        zh ? "已导入 \(n) 个账号" : "Imported \(n) account(s)"
    }
    static var quit: String            { zh ? "退出"               : "Quit" }
    static var cancel: String          { zh ? "取消"               : "Cancel" }
    static var justUpdated: String     { zh ? "刚刚更新"            : "Just updated" }
    static var refreshing: String      { zh ? "刷新中"              : "Refreshing" }
    static var refreshed: String       { zh ? "已刷新"              : "Refreshed" }
    static var switchModeTitle: String {
        zh ? "选择切换方式" : "Choose How to Switch"
    }
    static var switchModeInfo: String {
        zh
            ? "「仅切换」只写入账号，不退出 Codex（不中断任务，但需 Codex 下次重新读取才生效）。\n「切换并重启」会强制退出并重开 Codex 立即生效（会中断进行中的任务）。"
            : "\"Switch Only\" writes the account without quitting Codex (no task interruption, but takes effect only when Codex re-reads auth).\n\"Switch & Restart\" force-quits and reopens Codex for immediate effect (interrupts running tasks)."
    }
    static var switchOnly: String      { zh ? "仅切换（不退出）" : "Switch Only" }
    static var switchAndRestart: String { zh ? "切换并重启 Codex" : "Switch & Restart" }
    static var cannotActivateNoIdToken: String {
        zh ? "该账号缺少 id_token 且无法续期，请重新授权后再激活" : "This account has no id_token and could not refresh; re-authorize before activating"
    }
    static var later: String            { zh ? "稍后" : "Later" }
    static var checkForUpdates: String  { zh ? "检查更新" : "Check for Updates" }
    static var retry: String            { zh ? "重试" : "Retry" }
    static var downloadUpdate: String   { zh ? "下载" : "Download" }
    static var installUpdateNow: String { zh ? "现在更新" : "Update Now" }
    static var updateChecking: String   { zh ? "正在检查更新" : "Checking for updates" }
    static var updateCheckingDetail: String {
        zh ? "正在获取 GitHub 最新版本。" : "Fetching the latest version from GitHub."
    }
    static func updateAvailableTitle(_ version: String) -> String {
        zh ? "发现新版本 \(version)" : "Update available \(version)"
    }
    static func updateAvailableDetail(_ size: String) -> String {
        zh ? "大小 \(size) · 下载完成后可选择安装。" : "\(size) · Choose whether to install after downloading."
    }
    static var updateDownloading: String { zh ? "正在下载更新" : "Downloading update" }
    static func updateDownloadingDetail(_ percent: Int, _ size: String) -> String {
        zh ? "\(percent)% · \(size)" : "\(percent)% · \(size)"
    }
    static var updateReadyToInstall: String { zh ? "更新已下载" : "Update downloaded" }
    static func updateReadyToInstallDetail(_ name: String) -> String {
        zh ? "\(name) 已准备好，可随时安装。" : "\(name) is ready to install."
    }
    static var updateInstalling: String { zh ? "正在安装更新" : "Installing update" }
    static var updateInstallingDetail: String {
        zh ? "codex-bar 将自动退出并重新打开。" : "codex-bar will quit and reopen automatically."
    }
    static func updateInstallConfirmTitle(_ version: String) -> String {
        zh ? "安装 \(version)？" : "Install \(version)?"
    }
    static var updateInstallConfirmInfo: String {
        zh
            ? "安装时会退出并替换 codex-bar，完成后自动重新打开。"
            : "Installing will quit and replace codex-bar, then reopen it automatically."
    }
    static var updateInstallConfirmButton: String { zh ? "安装并重启" : "Install & Relaunch" }
    static var updateUpToDate: String { zh ? "已是最新版本" : "Already up to date" }
    static var updateUpToDateDetail: String {
        zh ? "当前安装版本与最新发布版本一致。" : "The installed version matches the latest release."
    }
    static var updateFailedTitle: String { zh ? "更新失败" : "Update failed" }
    static var updateNotificationTitle: String {
        zh ? "codex-bar 有新版本" : "codex-bar update available"
    }
    static func updateNotificationBody(_ name: String) -> String {
        zh ? "\(name) 已发布，点按打开菜单并安装。" : "\(name) is available. Click to open the menu and install it."
    }
    static func updateInstalledTitle(_ version: String) -> String {
        zh ? "已更新到 \(version)" : "Updated to \(version)"
    }
    static func updateInstalledDetail(_ currentVersion: String) -> String {
        zh ? "当前运行版本：\(currentVersion)" : "Current running version: \(currentVersion)"
    }
    static var dismissUpdateInstalled: String {
        zh ? "关闭更新完成提示" : "Dismiss update completed"
    }
    static var updateInstalledNotificationTitle: String {
        zh ? "codex-bar 更新完成" : "codex-bar update complete"
    }
    static func updateInstalledNotificationBody(_ version: String) -> String {
        zh ? "已升级至 \(version)。" : "Updated to \(version)."
    }
    static var updateErrorInvalidResponse: String {
        zh ? "GitHub 返回内容不可识别" : "GitHub returned an unrecognized response"
    }
    static func updateErrorBadStatus(_ status: Int) -> String {
        zh ? "GitHub 请求失败：HTTP \(status)" : "GitHub request failed: HTTP \(status)"
    }
    static var updateErrorNoAsset: String {
        zh ? "最新 release 中没有可安装的 codexAppBar zip" : "The latest release has no installable codexAppBar zip"
    }
    static var updateErrorDownloadMissingFile: String {
        zh ? "下载完成但找不到临时文件" : "Download finished but the temporary file is missing"
    }
    static var updateErrorDigestMismatch: String {
        zh ? "下载包 SHA-256 校验不一致" : "Downloaded package SHA-256 did not match"
    }
    static var updateErrorAppNotFound: String {
        zh ? "压缩包中没有找到 codexAppBar.app" : "Could not find codexAppBar.app in the archive"
    }
    static var updateErrorBundleIdentifierMismatch: String {
        zh ? "下载的 App 标识与当前 App 不一致" : "Downloaded app identifier does not match this app"
    }
    static var updateErrorStagedVersionMismatch: String {
        zh ? "下载的 App 版本号不匹配" : "Downloaded app build version does not match the release"
    }
    static var updateErrorAdHocDowngrade: String {
        zh
            ? "更新包使用临时（ad-hoc）签名，安装后会导致辅助功能等系统权限失效，已阻止覆盖当前已签名版本"
            : "The update package is ad-hoc signed and would reset macOS permissions. Replacing a signed build was blocked."
    }
    static var updateErrorTranslocated: String {
        zh ? "当前 App 仍在 macOS 随机转移路径中运行，请先移动到 Applications 后再更新" : "The app is running from a macOS translocation path. Move it to Applications first."
    }
    static func updateErrorInstallLocationNotWritable(_ path: String) -> String {
        zh ? "无法写入安装目录：\(path)" : "Cannot write to install location: \(path)"
    }
    static func updateErrorToolFailed(_ message: String) -> String {
        zh ? "更新工具执行失败：\(message)" : "Update tool failed: \(message)"
    }
    static func updateErrorInstallerLaunchFailed(_ reason: String) -> String {
        zh ? "无法启动安装器：\(reason)" : "Could not launch installer: \(reason)"
    }

    static func available(_ n: Int, _ total: Int) -> String {
        zh ? "\(n)/\(total) 可用" : "\(n)/\(total) Available"
    }
    static func minutesAgo(_ m: Int) -> String {
        zh ? "\(m) 分钟前更新" : "Updated \(m) min ago"
    }
    static func hoursAgo(_ h: Int) -> String {
        zh ? "\(h) 小时前更新" : "Updated \(h) hr ago"
    }
    // MARK: - AccountRowView
    static var reauth: String          { zh ? "重新授权"     : "Re-authorize" }
    static var switchBtn: String       { zh ? "切换"         : "Switch" }
    static func confirmDelete(_ name: String) -> String {
        zh ? "确认删除 \(name)？" : "Delete \(name)?"
    }
    static var delete: String         { zh ? "删除"     : "Delete" }
    static var tokenExpiredHint: String {
        zh ? "授权已失效，请重新授权" : "Authorization is no longer valid. Please re-authorize"
    }
    static var tokenRefreshFailed: String { zh ? "Token 续期失败，请检查网络后重试" : "Token refresh failed. Check your connection and try again." }
    static var accountSuspended: String { zh ? "账号已停用" : "Account suspended" }

    // MARK: - Reset countdown
    static var resetSoon: String { zh ? "即将重置" : "Resetting soon" }
    static func resetAtDate(_ dateTime: String) -> String {
        zh ? "\(dateTime) 重置" : "Resets \(dateTime)"
    }

    // MARK: - Token stats
    static var tokenRangeToday: String { zh ? "今日" : "Today" }
    static var tokenRangeWeek: String  { zh ? "本周" : "This Week" }
    static var tokenRangeMonth: String { zh ? "本月" : "This Month" }
    static var tokenTotal: String      { zh ? "Token 用量" : "Tokens Used" }
    static func tokenThreadCount(_ n: Int) -> String {
        zh ? "\(n) 个会话" : "\(n) threads"
    }
    static func tokenDailyUsage(_ compactValue: String) -> String {
        zh ? "\(compactValue) Token" : "\(compactValue) tokens"
    }

    // MARK: - CodexRadar
    static func codexResetWindowOpen(_ resetTime: String) -> String {
        zh ? "速蹬窗口已开启，预计于 \(resetTime) 重置" : "Speedrun window is open, expected to reset at \(resetTime)"
    }
    static var codexResetWindowFallback: String { zh ? "速蹬窗口已开启" : "Speedrun window is open" }
    static var codexResetWindowSourceHelp: String { zh ? "打开官方证据" : "Open official source" }
    static var radarScoreTitle: String { zh ? "模型智商" : "Model IQ" }
    static var radarScoreExplanationTitle: String { zh ? "评分说明" : "About the score" }
    static var radarFourTasks: String { zh ? "四项评测" : "4 tasks" }
    static var radarTestWindow: String { zh ? "本轮测试" : "Test window" }
    static func radarScoreMethod(maximumScore: Int = 150) -> String {
        zh ? "与 Codex Radar 首页降智雷达使用同一轮四项评测，总分 \(maximumScore)。按数据源公布的权重汇总最终分项成绩：当前秦始皇 40%、庞贝 30%、鹈鹕和糖果各 15%。缺少任一分项时显示 —，真实零分保留。模型和推理档位随数据源更新，每 15 分钟刷新；本轮测试时间为成绩所属批次。排名使用未取整分数，表格保留两位小数。"
           : "The same four-task evaluation round as Codex Radar's homepage, on a \(maximumScore)-point scale. Final task grades use the published weights: currently Qin Shi Huang 40%, Pompeii 30%, Pelican and Candy 15% each. Missing components show —; real zeroes remain. Models and efforts follow the source, refreshed every 15 minutes. The test window identifies the evaluation round. Ranks use unrounded scores; the table shows two decimals."
    }
    static var radarOriginalScoreMethod: String {
        zh ? "采用数据源最终分项成绩及公布权重；缺项不补零。"
           : "Uses final task grades and the source's published weights; missing grades are not zero."
    }
    static var radarPartialDataNotice: String {
        zh ? "部分档位成绩不完整 · 可刷新重试" : "Some results are incomplete · refresh to retry"
    }
    static var radarMatrixNotice: String {
        zh ? "— 表示不支持该档位；待测 表示尚未取得完整成绩；0 为有效分数。保留两位小数，悬停查看精确分数、覆盖题数和排名。"
           : "— means unsupported effort; TBD means incomplete grades; 0 is valid. Values show two decimals. Hover for precise scores, coverage and rank."
    }
    static func radarGradedSelections(scored: Int, total: Int) -> String {
        zh ? "\(scored)/\(total) 个档位有成绩 · — 暂无评分" : "\(scored)/\(total) graded · — awaiting grades"
    }
    static func radarGradedSelectionCount(scored: Int, total: Int) -> String {
        zh ? "\(scored)/\(total) 档有成绩" : "\(scored)/\(total) graded"
    }
    static var radarPublicSummary: String { zh ? "公开聚合成绩" : "Public scores" }
    static var radarScoreCached: String { zh ? "上次数据" : "Cached" }
    static var modelQualityTitle: String { zh ? "模型质量" : "Model Quality" }
    static var modelQualityRefreshHelp: String { zh ? "刷新模型智商" : "Refresh Model IQ" }
    static var modelQualityOpenHelp: String { zh ? "打开 CodexRadar" : "Open CodexRadar" }
    static var modelQualityJustNow: String { zh ? "刚刚" : "Just now" }
    static func modelQualityMinutesAgo(_ minutes: Int) -> String {
        zh ? "\(minutes) 分钟前" : "\(minutes)m ago"
    }
    static func modelQualityHoursAgo(_ hours: Int) -> String {
        zh ? "\(hours) 小时前" : "\(hours)h ago"
    }
    static func modelQualityDetail(
        model: String,
        score: String,
        passCount: String?,
        rank: Int?
    ) -> String {
        let prefix: String? = rank.map { zh ? "第 \($0) 名" : "No. \($0)" }
        if zh {
            if let passCount {
                return [prefix, "\(model) · IQ \(score) · 通过 \(passCount) 题"]
                    .compactMap { $0 }
                    .joined(separator: "：")
            }
            return [prefix, "\(model) · IQ \(score)"]
                .compactMap { $0 }
                .joined(separator: "：")
        }
        if let passCount {
            return [prefix, "\(model) · IQ \(score) · \(passCount) passed"]
                .compactMap { $0 }
                .joined(separator: ": ")
        }
        return [prefix, "\(model) · IQ \(score)"]
            .compactMap { $0 }
            .joined(separator: ": ")
    }
    static func modelQualityCellHelp(model: String, passCount: String?) -> String {
        guard let passCount else { return model }
        return zh ? "\(model)，通过 \(passCount) 题" : "\(model), \(passCount) passed"
    }
    static func modelQualityCellAccessibility(
        model: String,
        score: String,
        coverage: String?,
        rank: Int? = nil
    ) -> String {
        let prefix = rank.map { zh ? "第 \($0) 名，" : "No. \($0), " } ?? ""
        guard let coverage else { return zh ? "\(prefix)\(model)，模型智商 \(score)" : "\(prefix)\(model), Model IQ \(score)" }
        return zh
            ? "\(prefix)\(model)，模型智商 \(score)，覆盖 \(coverage) 题"
            : "\(prefix)\(model), Model IQ \(score), coverage \(coverage) tasks"
    }

    static var modelQualityReading: String { zh ? "正在读取 codexradar.com" : "Reading codexradar.com" }
    static var modelQualityNoData: String { zh ? "暂无模型智商数据" : "No Model IQ data" }
}

extension NativeAntigravityError: LocalizedError {
    nonisolated var errorDescription: String? {
        switch self {
        case .missingDesktop: return L.zh ? "请先安装并打开 Antigravity 桌面应用。" : "Install and open Antigravity desktop."
        case .accessibility: return L.zh ? "请在系统设置 → 隐私与安全性 → 辅助功能中允许 codex-bar（若已勾选，先选中点「-」移除再重新添加），再重试。" : "Allow codex-bar in System Settings → Privacy & Security → Accessibility (if already checked, remove with '-' and re-add), then retry."
        case .accountView: return L.zh ? "请在 Antigravity 打开设置 → 账号，然后点击面板右上角的刷新按钮。" : "Open Settings → Account in Antigravity, then use Refresh at the top right of the panel."
        case .needsLogin: return L.zh ? "请在 Antigravity 的 Google 登录页完成授权。" : "Complete Google sign-in in Antigravity."
        case .identityChanged: return L.zh ? "桌面账号已改变，请重新核对后操作。" : "The desktop account changed. Check it before continuing."
        case .unavailableQuota: return L.zh ? "尚未取得可核对的额度，请在 Antigravity 设置 → 模型查看额度后刷新。" : "Open Models in Antigravity Settings and refresh to read its quota."
        case .commandTimedOut: return L.zh ? "读取 Antigravity 额度超时。" : "Reading Antigravity quota timed out."
        case .activityUnavailable: return L.zh ? "暂时读不到 Antigravity 的本机会话状态。" : "Antigravity’s local conversation status is temporarily unavailable."
        }
    }
}

extension CodexRadarError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return L.zh ? "CodexRadar 响应无效" : "Invalid CodexRadar response"
        case .httpStatus(let status):
            return L.zh ? "CodexRadar 服务暂不可用 (HTTP \(status))" : "CodexRadar unavailable (HTTP \(status))"
        case .staleResponse:
            return L.zh ? "数据源暂未更新，请稍后重试" : "Source data is stale. Try again later."
        }
    }
}

extension AppUpdateError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .invalidReleaseResponse:
            return L.updateErrorInvalidResponse
        case .badServerStatus(let status):
            return L.updateErrorBadStatus(status)
        case .noInstallableAsset:
            return L.updateErrorNoAsset
        case .downloadMissingFile:
            return L.updateErrorDownloadMissingFile
        case .digestMismatch:
            return L.updateErrorDigestMismatch
        case .appNotFoundInArchive:
            return L.updateErrorAppNotFound
        case .bundleIdentifierMismatch:
            return L.updateErrorBundleIdentifierMismatch
        case .stagedVersionMismatch:
            return L.updateErrorStagedVersionMismatch
        case .adHocDowngrade:
            return L.updateErrorAdHocDowngrade
        case .translocatedApp:
            return L.updateErrorTranslocated
        case .installLocationNotWritable(let path):
            return L.updateErrorInstallLocationNotWritable(path)
        case .toolFailed(let message):
            return L.updateErrorToolFailed(message)
        case .installerLaunchFailed(let reason):
            return L.updateErrorInstallerLaunchFailed(reason)
        }
    }
}

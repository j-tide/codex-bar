import AppKit
import SwiftUI

struct AntigravityActivityView: View {
    @Environment(\.popupLiveUpdates) private var liveUpdates
    @ObservedObject var activityCenter = AntigravityTaskCenter.shared
    @ObservedObject var notifications = TaskNotificationService.shared
    let account: AntigravityLoginIdentity?
    let checkingAccount: Bool
    var isSwitchingAccount: Bool
    var onOpenNotificationSettings: (@escaping (Bool) -> Void) -> Void = { $0(false) }

    var body: some View {
        PopupSection(title: L.zh ? "对话活动" : "Task activity", spacing: 10) {
            if !isSwitchingAccount {
                ActivitySummaryStrip(attention: 0, running: activityCenter.runningCount, unread: activityCenter.readyCount)
            }
            Spacer()
            TaskNotificationControl(openSettings: onOpenNotificationSettings, notifications: notifications)
        } content: {
            ScrollView {
                if isSwitchingAccount {
                    status(L.zh ? "正在切换 Antigravity 账号" : "Switching Antigravity accounts")
                } else if account == nil {
                    status(checkingAccount ? (L.zh ? "正在核对 Antigravity 当前账号" : "Checking the current Antigravity account")
                           : (L.zh ? "核对当前 Antigravity 账号后可查看对话" : "Check the current Antigravity account to see conversations"))
                } else if activityCenter.needsAccessibilityPermission {
                    status(L.zh ? "允许当前运行的 codex-bar 读取 Antigravity 窗口。" : "Allow this copy of codex-bar to read the Antigravity window.",
                           title: L.zh ? "需要辅助功能权限" : "Accessibility access needed")
                    HStack(spacing: 8) {
                        Button(L.zh ? "打开辅助功能设置" : "Open Accessibility Settings", action: AntigravitySwitchPrompt.openAccessibilitySettings)
                            .popupGlassButton(compact: true)
                        Button(L.zh ? "定位此应用" : "Show this app") {
                            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        }.buttonStyle(.borderless)
                    }
                    .font(.caption)
                    .help(Bundle.main.bundlePath)
                } else if activityCenter.sidebarUnavailable {
                    status(L.zh ? "请打开 Antigravity 桌面的对话侧栏" : "Open the conversation sidebar in Antigravity desktop",
                           title: L.zh ? "暂时无法读取" : "Activity unavailable")
                } else if let error = activityCenter.loadError {
                    status(error, title: L.zh ? "暂时无法读取" : "Activity unavailable")
                } else if !activityCenter.hasLoadedOnce && activityCenter.items.isEmpty {
                    status(L.zh ? "正在读取 Antigravity 对话" : "Reading Antigravity conversations")
                } else if activityCenter.items.isEmpty {
                    TaskActivityEmptyState(title: L.zh ? "当前账号暂无进行中或未读对话" : "No active or unread conversations")
                        .frame(maxWidth: .infinity)
                } else {
                    LazyVStack(spacing: 4) {
                        ForEach(activityCenter.items) { item in
                            AntigravityActivityRow(item: item) {
                                activityCenter.openConversation(item)
                            }
                        }
                    }
                }
            }
        }
        .task(id: isSwitchingAccount) {
            guard liveUpdates, !isSwitchingAccount, account != nil else { return }
            await activityCenter.refreshOnce()
        }
    }

    private func status(_ message: String, title: String? = nil) -> some View {
        TaskActivityEmptyState(title: title ?? (L.zh ? "暂无对话活动" : "No task activity"), detail: message)
    }
}

private struct AntigravityActivityRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let item: AntigravityConversationActivity
    let onOpen: () -> Void
    @State private var hovered = false

    private var title: String {
        item.title.isEmpty ? (L.zh ? "新对话" : "New conversation") : item.title
    }

    private var stateText: String {
        switch item.phase {
        case .running: L.zh ? "处理中" : "Running"
        case .background: L.zh ? "后台运行" : "In background"
        case .ready: L.zh ? "完成 · 未读" : "Done · unread"
        }
    }

    private var stateColor: Color {
        item.phase == .ready ? CodexStatusPalette.ok : CodexStatusPalette.running
    }

    var body: some View {
        Button(action: onOpen) {
            TaskActivityLine(
                title: title,
                stateText: stateText,
                stateColor: stateColor,
                stateIcon: item.phase == .ready ? "checkmark" : nil,
                showsOpenIndicator: true,
                hovered: hovered
            )
        }
        .buttonStyle(.plain)
        .focusable(false)
        .focusEffectDisabled()
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: hovered)
        .help("\(title)\n\(stateText) · \(L.zh ? "打开 Antigravity" : "Open Antigravity")")
    }
}

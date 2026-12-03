import AppKit
import SwiftUI

struct AntigravityActivityView: View {
    @Environment(\.popupLiveUpdates) private var liveUpdates
    let account: AntigravityLoginIdentity?
    let checkingAccount: Bool
    var isSwitchingAccount: Bool
    @State private var state = LoadState.loading

    private enum LoadState {
        case loading
        case ready([AntigravityConversationActivity])
        case permissionRequired
        case unavailable(String)
    }

    var body: some View {
        PopupSection(title: L.zh ? "对话活动" : "Task activity", spacing: 10) {
            if !isSwitchingAccount, case .ready(let items) = state {
                ActivitySummaryStrip(attention: 0, running: items.count, unread: 0)
            }
            Spacer()
        } content: {
            ScrollView {
                if isSwitchingAccount {
                    status(L.zh ? "正在切换 Antigravity 账号" : "Switching Antigravity accounts")
                } else if account == nil {
                    status(checkingAccount ? (L.zh ? "正在核对 Antigravity 当前账号" : "Checking the current Antigravity account")
                           : (L.zh ? "核对当前 Antigravity 账号后可查看对话" : "Check the current Antigravity account to see conversations"))
                } else {
                    switch state {
                    case .loading:
                        status(L.zh ? "正在读取 Antigravity 对话" : "Reading Antigravity conversations")
                    case .permissionRequired:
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
                    case .unavailable(let message):
                        status(message, title: L.zh ? "暂时无法读取" : "Activity unavailable")
                    case .ready(let items) where items.isEmpty:
                        TaskActivityEmptyState(title: L.zh ? "当前账号暂无进行中的对话" : "No running conversations for this account")
                            .frame(maxWidth: .infinity)
                    case .ready(let items):
                        LazyVStack(spacing: 4) {
                            ForEach(items) { item in
                                TaskActivityLine(title: item.title.isEmpty ? (L.zh ? "新对话" : "New conversation") : item.title,
                                                 stateText: item.phase == .background ? (L.zh ? "后台运行" : "In background") : (L.zh ? "处理中" : "Running"),
                                                 stateColor: CodexStatusPalette.running)
                                    .help(item.title)
                            }
                        }
                    }
                }
            }
        }
        .task(id: isSwitchingAccount) {
            state = .loading
            guard liveUpdates, !isSwitchingAccount, let account else { return }
            while !Task.isCancelled {
                do {
                    let snapshot = try await AntigravityDesktopAccess.shared.runningConversations(for: account)
                    try Task.checkCancellation()
                    state = snapshot.map(LoadState.ready) ?? .unavailable(
                        L.zh ? "请打开 Antigravity 桌面的对话侧栏" : "Open the conversation sidebar in Antigravity desktop"
                    )
                } catch NativeAntigravityError.accessibility {
                    guard !Task.isCancelled else { return }
                    state = .permissionRequired
                } catch {
                    guard !Task.isCancelled else { return }
                    state = .unavailable(error.localizedDescription)
                }
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
            }
        }
    }

    private func status(_ message: String, title: String? = nil) -> some View {
        TaskActivityEmptyState(title: title ?? (L.zh ? "暂无对话活动" : "No task activity"), detail: message)
    }
}

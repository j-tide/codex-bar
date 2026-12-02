import SwiftUI

struct AntigravityActivityView: View {
    @Environment(\.popupLiveUpdates) private var liveUpdates
    var isSwitchingAccount: Bool
    @State private var state = LoadState.loading

    private enum LoadState {
        case loading
        case ready([AntigravityConversationActivity])
        case unavailable(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Text(L.zh ? "对话活动" : "Task activity")
                    .font(.system(size: 13, weight: .medium))
                if !isSwitchingAccount, case .ready(let items) = state {
                    ActivitySummaryStrip(attention: 0, running: items.count, unread: 0)
                }
                Spacer()
            }
            .frame(height: 25)

            if isSwitchingAccount {
                status(L.zh ? "正在切换 Antigravity 账号" : "Switching Antigravity accounts")
            } else {
                switch state {
                case .loading:
                    status(L.zh ? "正在读取 Antigravity 对话" : "Reading Antigravity conversations")
                case .unavailable(let message):
                    status(message)
                case .ready(let items) where items.isEmpty:
                    status(L.zh ? "当前侧栏暂无进行中的对话" : "No running conversations visible in the sidebar")
                case .ready(let items):
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(items) { item in
                                HStack(spacing: 8) {
                                    Image(systemName: "text.bubble.fill")
                                        .foregroundStyle(PopupLayout.accent)
                                        .accessibilityHidden(true)
                                    Text(item.title).lineLimit(1).help(item.title)
                                    Spacer(minLength: 4)
                                    Label(L.zh ? "处理中" : "Running", systemImage: "circle.dotted")
                                        .font(.caption)
                                        .foregroundStyle(CodexStatusPalette.running)
                                        .fixedSize()
                                }
                                .font(.system(size: 12, weight: .medium))
                                .padding(8)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .task(id: isSwitchingAccount) {
            state = .loading
            guard liveUpdates, !isSwitchingAccount else { return }
            while !Task.isCancelled {
                do {
                    let snapshot = try await AntigravityDesktopAccess.shared.runningConversations()
                    try Task.checkCancellation()
                    state = snapshot.map(LoadState.ready) ?? .unavailable(
                        L.zh ? "请打开 Antigravity 桌面的对话侧栏" : "Open the conversation sidebar in Antigravity desktop"
                    )
                } catch {
                    guard !Task.isCancelled else { return }
                    state = .unavailable(error.localizedDescription)
                }
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
            }
        }
    }

    private func status(_ message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "bubble.left.and.bubble.right")
                .font(.system(size: 25))
                .accessibilityHidden(true)
            Text(message)
                .font(.system(size: 11))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

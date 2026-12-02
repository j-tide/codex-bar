import SwiftUI

struct AntigravityConversationListView: View {
    @ObservedObject var conversations: AntigravityConversations
    @Environment(\.popupLiveUpdates) private var liveUpdates

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L.zh ? "对话" : "Conversations").font(.system(size: 13, weight: .medium))
                Spacer()
                if case .ready(let rows) = conversations.state, !rows.isEmpty {
                    Text("\(rows.count)").monospacedDigit().font(.caption2).foregroundStyle(.secondary)
                }
            }.frame(height: 25)
            switch conversations.state {
            case .loading:
                Text(L.zh ? "正在读取本机对话…" : "Reading local conversations…").font(.caption).foregroundStyle(.secondary)
            case .unavailable:
                HStack {
                    Text(L.zh ? "暂时无法读取对话" : "Conversations unavailable").foregroundStyle(.secondary)
                    Button(L.zh ? "重试" : "Retry") { Task { await conversations.refresh() } }.buttonStyle(.borderless)
                }.font(.caption)
            case .ready(let rows) where rows.isEmpty:
                Text(L.zh ? "暂无本机对话" : "No local conversations").font(.caption).foregroundStyle(.secondary)
            case .ready(let rows):
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(rows) { row in
                            conversationRow(row)
                            if row.id != rows.last?.id { Divider() }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("antigravity-conversations")
        .task {
            guard liveUpdates else { return }
            while !Task.isCancelled {
                await conversations.refresh()
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
            }
        }
    }

    private func conversationRow(_ row: AntigravityConversation) -> some View {
        let title = row.title.isEmpty ? (L.zh ? "未命名对话" : "Untitled conversation") : row.title
        return HStack(alignment: .firstTextBaseline, spacing: 7) {
            if let status = row.status {
                Circle().fill(status == .running ? Color.accentColor : Color.secondary.opacity(0.45))
                    .frame(width: 6, height: 6).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1).help(title)
                if let status = row.status {
                    Text(status == .running ? (L.zh ? "进行中" : "Running") : (L.zh ? "空闲" : "Idle"))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if let date = row.modifiedAt {
                Text(Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened) :
                        date.formatted(.dateTime.month(.twoDigits).day(.twoDigits)))
                    .font(.caption2).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                    .help(date.formatted(date: .abbreviated, time: .shortened))
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

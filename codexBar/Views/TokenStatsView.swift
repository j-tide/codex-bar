import SwiftUI

struct TokenStatsView: View {
    @Environment(\.popupLiveUpdates) private var liveUpdates
    @EnvironmentObject var language: LanguageSettings
    @ObservedObject var service: TokenStatsService = .shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    if let stat = service.stat {
                        AnimatedMetric(value: Double(stat.totalTokens), format: .tokens)
                            .font(.system(size: 23, weight: .medium)).foregroundStyle(Color.accentColor)
                    } else {
                        Text(service.loading ? (L.zh ? "正在读取…" : "Loading…") : (L.zh ? "暂无用量数据" : "Usage unavailable"))
                            .font(.system(size: 12)).foregroundStyle(.secondary).frame(height: 28)
                    }
                    let summary = service.platform == .codex ? L.tokenTotal : "\(service.platform.name) \(L.tokenTotal)"
                    Text("\(service.range.label) · \(summary)").font(.system(size: 10)).foregroundStyle(.secondary)
                        .help(L.zh ? "本机 \(service.platform.name) 会话，按本地日历统计输入、缓存与输出。" : "Local \(service.platform.name) sessions, including input, cache and output by calendar date.")
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 5) {
                    PopupSegmentedChoice(choices: TokenStatsRange.allCases, selection: Binding(
                        get: { service.range }, set: { service.switchTo($0) }
                    ), minimumWidth: L.zh ? 44 : 56, segmentHeight: 24,
                       text: rangeTitle, accessibleName: { $0.label })
                    .id(language.identity)
                    HStack(spacing: 5) {
                        if service.loading { ProgressView().controlSize(.mini) }
                        TokenOutputSpeedLabel(platform: service.platform)
                            .lineLimit(1)
                        Text(service.stat.map { L.tokenThreadCount($0.threadCount) } ?? "")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
            }
            Divider().padding(.top, 2)
            HStack {
                Text(L.zh ? "用量趋势" : "Usage history")
                    .font(.system(size: 10, weight: .medium))
                Spacer()
                Text(L.zh ? "固定时间范围" : "Fixed date ranges")
                    .font(.system(size: 8)).foregroundStyle(.secondary)
            }
            if service.stat != nil {
                TokenUsageHistoryView(daily: service.daily)
                if service.readFailed { Text(L.zh ? "上次成功读取的用量" : "Last successful usage reading").font(.caption2).foregroundStyle(.secondary) }
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .task(id: service.platform) {
            guard liveUpdates else { return }
            if service.stat != nil {
                // Render cached content first without competing with opening layout.
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled else { return }
            }
            service.refreshIfNeeded()
        }
    }


    private func rangeTitle(_ range: TokenStatsRange) -> String {
        guard !L.zh else { return range.label }
        switch range {
        case .today: return "Today"
        case .week: return "Week"
        case .month: return "Month"
        }
    }
}

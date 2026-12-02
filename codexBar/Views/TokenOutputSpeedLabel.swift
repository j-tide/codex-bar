import SwiftUI

struct TokenOutputSpeedLabel: View {
    @Environment(\.popupLiveUpdates) private var liveUpdates
    let platform: UsagePlatform
    @State private var speed: TokenOutputSpeed = .unavailable

    var body: some View {
        Text(Self.label(speed, chinese: L.zh))
            .font(.system(size: 10, weight: .medium)).monospacedDigit()
            .foregroundStyle(.secondary)
            .help(L.zh ? "当前为近 5 秒同平台输出增量。上次均速来自可核对的单次生成区间。" : "Live output uses a shared five-second window. The last average uses a measured generation interval.")
            .task(id: platform) {
                speed = .unavailable
                guard liveUpdates else { return }
                let monitor = NativeOutputMonitor(platform: platform)
                while !Task.isCancelled {
                    let measured = await monitor.read()
                    guard !Task.isCancelled else { return }
                    if speed != measured { speed = measured }
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
            }
    }

    static func label(_ speed: TokenOutputSpeed, chinese: Bool) -> String {
        switch speed {
        case .idle: return chinese ? "空闲" : "Idle"
        case .waiting: return chinese ? "等待采样" : "Sampling"
        case .unavailable: return chinese ? "暂无测速" : "Speed unavailable"
        case .last(let rate):
            return "\(chinese ? "上次均速" : "Last average") \(rate.formatted(.number.precision(.fractionLength(0)))) tok/s"
        case let .live(rate, sessions):
            let name = sessions == 1 ? (chinese ? "当前输出" : "Output") : (chinese ? "\(sessions) 会话合计" : "\(sessions) sessions")
            return "\(name) \(rate.formatted(.number.precision(.fractionLength(0)))) tok/s"
        }
    }
}

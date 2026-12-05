import SwiftUI

struct AccountAvailabilitySummary: View {
    @EnvironmentObject private var language: LanguageSettings
    private let counts: [AccountQuotaAvailability: Int]
    private let cachedCount: Int

    init(available: Int, unavailable: Int) {
        counts = [.available: available, .unavailable: unavailable]
        cachedCount = 0
    }

    init(states: [AccountQuotaAvailability], cachedCount: Int = 0) {
        counts = states.reduce(into: [:]) { $0[$1, default: 0] += 1 }
        self.cachedCount = cachedCount
    }

    private var reported: [AccountQuotaAvailability] {
        AccountQuotaAvailability.allCases.filter { counts[$0, default: 0] > 0 }
    }

    private var available: Int { counts[.available, default: 0] }
    private var unavailable: Int { counts[.unavailable, default: 0] }
    private var hasUnconfirmed: Bool { counts[.partial] != nil || counts[.unread] != nil }

    private func name(_ state: AccountQuotaAvailability) -> String {
        switch state {
        case .available: L.zh ? "可用" : "available"
        case .unavailable: L.zh ? "不可用" : "unavailable"
        case .partial: L.zh ? "读数不全" : "partial"
        case .unread: L.zh ? "待读取" : "unread"
        }
    }

    var label: String {
        let states = reported
        guard let first = states.first else { return L.zh ? "暂无账号" : "No accounts" }
        if !hasUnconfirmed && unavailable > 0 {
            return "\(available) \(name(.available)) · \(unavailable) \(name(.unavailable))"
        }
        if states.count == 1 {
            let title = first == .available ? (L.zh ? "全部可用" : "All available") : name(first).localizedCapitalized
            return "\(title) · \(counts[first, default: 0])"
        }
        return states.map { "\(counts[$0, default: 0]) \(name($0))" }.joined(separator: " · ")
    }

    private var unconfirmedIcon: String {
        if unavailable > 0 { return "exclamationmark.circle.fill" }
        switch reported {
        case [.unread]: return "clock"
        case [.partial]: return "circle.lefthalf.filled"
        default: return "person.2"
        }
    }

    private var helpText: String {
        if cachedCount > 0 {
            return L.zh
                ? "\(label)。按各账号最近一次的额度统计，其中 \(cachedCount) 个使用缓存读数。"
                : "\(label). Based on each account’s last quota reading, including \(cachedCount) cached."
        }
        if !hasUnconfirmed && unavailable > 0 {
            return L.zh ? "不可用包括授权失效、账号受限或额度耗尽" : "Unavailable includes expired authorization, restricted accounts, or exhausted quota"
        }
        return label
    }

    var body: some View {
        let _ = language.identity
        let tint: Color = unavailable > 0 ? CodexStatusPalette.unavailable : (available > 0 && !hasUnconfirmed ? CodexStatusPalette.ok : .secondary)
        HStack(spacing: 5) {
            if hasUnconfirmed {
                Image(systemName: unconfirmedIcon)
                ViewThatFits(in: .horizontal) {
                    Text(label).fixedSize()
                    let total = counts.values.reduce(0, +)
                    Text(L.zh ? "\(total) 个账号" : "\(total) accounts").fixedSize()
                }
            } else if unavailable > 0 {
                Text("\(available) \(name(.available))").foregroundStyle(.secondary)
                Text("·").foregroundStyle(.tertiary)
                Image(systemName: "exclamationmark.circle.fill")
                Text("\(unavailable) \(name(.unavailable))").fontWeight(.semibold)
            } else if available > 0 {
                Image(systemName: "checkmark.circle.fill")
                Text(L.zh ? "全部可用" : "All available")
                Text("·").opacity(0.5)
                Text("\(available)").fontWeight(.semibold)
            } else {
                Image(systemName: "person.crop.circle")
                Text(label)
            }
        }
        .font(.system(size: 10, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(tint)
        .padding(.horizontal, 8).frame(height: 25)
        .popupGlass(radius: PopupControlMetrics.compactRadius, tint: tint.opacity(unavailable > 0 ? 0.10 : 0.06))
        .fixedSize(horizontal: !hasUnconfirmed, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .help(helpText)
    }
}

struct AccountEmptyState: View {
    let hint: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "person.crop.circle.badge.plus")
                .font(.system(size: 28))
                .accessibilityHidden(true)
            Text(L.noAccounts)
            Text(hint).font(.caption)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Persistent scroll cues stay visible even when macOS hides its overlay scrollers.
struct AccountPoolScrollView<Content: View>: View {
    @EnvironmentObject private var language: LanguageSettings
    let accountCount: Int
    var showFooter: Bool = true
    @ViewBuilder var content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position = ScrollPosition(edge: .top)
    @State private var metrics = Metrics()

    private struct Metrics: Equatable {
        var offset: CGFloat = 0
        var viewport: CGFloat = 0
        var content: CGFloat = 0
        var maximum: CGFloat { max(0, content - viewport) }
        var canScroll: Bool { maximum > 1 }
        var canGoUp: Bool { offset > 1 }
        var canGoDown: Bool { offset < maximum - 1 }
    }

    private var placesRailInMargin: Bool { !showFooter }

    var body: some View {
        VStack(spacing: 6) {
            ScrollView(.vertical) {
                content().padding(.trailing, placesRailInMargin ? 0 : (metrics.canScroll ? 12 : 0))
            }
            .scrollIndicators(.hidden)
            .scrollPosition($position)
            .onScrollGeometryChange(for: Metrics.self) { geometry in
                Metrics(offset: max(0, geometry.contentOffset.y + geometry.contentInsets.top).rounded(),
                        viewport: geometry.containerSize.height.rounded(),
                        content: geometry.contentSize.height.rounded())
            } action: { _, value in
                metrics = value
            }
            .mask {
                if !showFooter {
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(
                            colors: [.black, (metrics.canGoDown && metrics.viewport > 18) ? .clear : .black],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 14)
                    }
                } else {
                    Color.black
                }
            }
            .overlay(alignment: .trailing) {
                scrollRail
                    .offset(x: placesRailInMargin ? 9 : 0)
                    .opacity(metrics.canScroll ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: metrics.canScroll)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            if showFooter && metrics.canScroll {
                HStack(spacing: 5) {
                    Image(systemName: metrics.canGoDown ? "arrow.down" : "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                    Text(L.zh ? "其他 \(accountCount) 个账号" : "\(accountCount) other accounts")
                    Text("·").foregroundStyle(.tertiary)
                    Text(metrics.canGoDown ? (L.zh ? "下滑查看更多" : "Scroll for more") : (L.zh ? "已到底部" : "End of list"))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 2)
                    scrollButton(up: true)
                    scrollButton(up: false)
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(PopupLayout.accent)
                .padding(.top, 4)
                .overlay(alignment: .top) { Rectangle().fill(.primary.opacity(0.08)).frame(height: 0.5) }
            }
        }
    }

    private var scrollRail: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let thumb = min(height, max(24, height * metrics.viewport / max(1, metrics.content)))
            let offset = (height - thumb) * min(1, metrics.offset / max(1, metrics.maximum))
            ZStack(alignment: .top) {
                Capsule().fill(.primary.opacity(0.07))
                Capsule().fill(.secondary.opacity(0.55)).frame(height: thumb).offset(y: offset)
            }
        }.frame(width: 4).padding(.trailing, 1)
    }

    private func scrollButton(up: Bool) -> some View {
        Button {
            let distance = max(40, metrics.viewport * 0.8) * (up ? -1 : 1)
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
                position.scrollTo(y: min(metrics.maximum, max(0, metrics.offset + distance)))
            }
        } label: {
            Image(systemName: up ? "chevron.up" : "chevron.down")
                .font(.system(size: 10, weight: .semibold))
        }
        .popupGlassButton(compact: true, iconOnly: true)
        .disabled(up ? !metrics.canGoUp : !metrics.canGoDown)
        .help(up ? (L.zh ? "向上翻看账号" : "Scroll accounts up") : (L.zh ? "向下翻看账号" : "Scroll accounts down"))
        .accessibilityLabel(up ? (L.zh ? "向上翻看账号" : "Scroll accounts up") : (L.zh ? "向下翻看账号" : "Scroll accounts down"))
    }
}

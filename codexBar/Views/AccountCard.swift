import SwiftUI

struct AccountPlanBadge {
    enum Tone: Hashable {
        case secondary, proFive, proTen, proTwentyFive, legacyPro, teal, indigo, purple, gray

        var color: Color {
            switch self {
            case .secondary: return .secondary
            case .proFive: return .blue
            case .proTen: return .indigo
            case .proTwentyFive, .legacyPro: return CodexStatusPalette.warning
            case .teal: return .teal
            case .indigo: return .indigo
            case .purple: return .purple
            case .gray: return .gray
            }
        }
    }

    let title: String
    let tone: Tone
}

struct AccountCard: View {
    @Environment(\.popupReduceMotion) private var reduceMotion
    @Environment(\.popupLiveUpdates) private var liveUpdates
    @State private var quotaRevealed = false
    private var quotaReveal: CGFloat { quotaRevealed || reduceMotion || !liveUpdates || onToggleDetails != nil ? 1 : 0 }
    private var showsExpandedBody: Bool { onToggleDetails == nil || isExpanded }

    let title: String
    let email: String
    var showsEmail = true
    let statusColor: Color
    let isActive: Bool
    let inset: Bool
    let compact: Bool
    var plan: AccountPlanBadge?
    var hasQuotaReadings = true
    var isExpanded = false
    var onToggleDetails: (() -> Void)? = nil
    let now: Date
    let quotas: [AccountQuotaSection]
    let validity: Validity?
    let actions: Actions
    var issue: Issue?
    var badge: Badge?
    var notice: Notice?
    var summary: Summary = .none

    struct Validity {
        let text: String
        let help: String
        var edit: (() -> Void)?
    }

    struct Actions {
        let accountName: String
        let refreshing: Bool
        let refresh: (() -> Void)?
        var reauthorize: (() -> Void)?
        let activate: (() -> Void)?
        var switching = false
        var disabled = false
        var removeFromList = false
        let delete: () -> Void
    }

    struct Badge {
        let text: String
        let symbol: String
        let color: Color
        let help: String
        let accessibilityLabel: String
    }

    struct Notice {
        let text: String
        let symbol: String
        let color: Color
        let help: String
    }

    enum Issue { case expired, suspended }

    struct SummaryReading: Equatable {
        let label: String
        let percentText: String
        let usedPercent: Double?
    }

    enum Summary {
        case none, expired, unread, readings([SummaryReading])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 7) {
            HStack(spacing: PopupSpacing.compact) {
                if let onToggleDetails {
                    Button(action: onToggleDetails) {
                        HStack(spacing: PopupSpacing.compact) {
                            headerLeadingContent
                            Spacer(minLength: PopupSpacing.compact)
                            if !isExpanded {
                                summaryLabel
                                    .fixedSize()
                                    .transition(.opacity)
                            }
                            disclosureChevron
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .help("\(title)\n\(toggleHelpText)")
                    .accessibilityHint(toggleHelpText)
                } else {
                    headerLeadingContent
                    Spacer(minLength: PopupSpacing.compact)
                }
                actionButtons.disabled(actions.disabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsExpandedBody {
                VStack(alignment: .leading, spacing: compact ? 5 : 7) {
                    if showsEmail {
                        HStack(spacing: 8) {
                            selectable {
                                Text(email).font(.system(size: 11)).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle).help(email)
                            }
                            Spacer(minLength: 0)
                            validityLabel
                        }
                    } else {
                        validityLabel
                    }
                    if let notice { noticeLabel(notice) }
                    if let issue {
                        issueLabel(issue)
                    } else {
                        AccountQuotaDetails(sections: quotas, now: now, reveal: quotaReveal)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, compact ? 6 : PopupSpacing.regular)
        .padding(.horizontal, inset ? 10 : 0)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isActive ? PopupLayout.accent.opacity(0.09) : Color.primary.opacity(0.03))
        )
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(
                    isActive ? PopupLayout.accent.opacity(0.32) : Color.primary.opacity(0.10),
                    lineWidth: isActive ? 1 : 0.75
                )
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: isActive)
        .help(email)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .task(id: hasQuotaReadings) {
            guard liveUpdates, !reduceMotion, hasQuotaReadings, !quotaRevealed else { return }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.7)) { quotaRevealed = true }
        }
        .onDisappear { quotaRevealed = false }
    }

    @ViewBuilder private var headerLeadingContent: some View {
        Circle().fill(statusColor).frame(width: 7, height: 7)
        titleLabel
        if let plan {
            AccountCardBadge(color: plan.tone.color) { Text(plan.title) }
        }
        if let badge {
            AccountCardBadge(color: badge.color) {
                Image(systemName: badge.symbol)
                Text(badge.text)
            }
            .help(badge.help)
            .accessibilityLabel(badge.accessibilityLabel)
            .accessibilityValue(badge.text)
        }
        if isActive {
            AccountCardBadge(color: PopupLayout.accent) {
                Image(systemName: "checkmark.circle.fill")
                Text(L.zh ? "当前账号" : "Current")
            }
        }
    }

    private var toggleHelpText: String {
        isExpanded
            ? (L.zh ? "点击收起完整额度" : "Click to collapse full quota")
            : (L.zh ? "点击展开完整额度" : "Click to expand full quota")
    }

    private var disclosureChevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 8.5, weight: .semibold))
            .foregroundStyle(isExpanded ? .secondary : .tertiary)
            .rotationEffect(.degrees(isExpanded ? 90 : 0))
            .frame(width: 12, height: 16)
            .accessibilityHidden(true)
    }

    @ViewBuilder private func selectable<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if let onToggleDetails {
            Button(action: onToggleDetails, label: content)
                .buttonStyle(.plain)
                .focusable(false)
        } else {
            content()
        }
    }

    @ViewBuilder private var titleLabel: some View {
        let label = Text(title)
            .font(.system(size: (compact && onToggleDetails != nil) ? 12 : 13, weight: isActive ? .semibold : .medium))
            .foregroundColor(.primary)
            .lineLimit(1).truncationMode(.middle)
        if onToggleDetails == nil {
            label.help(title)
        } else {
            label
        }
    }

    @ViewBuilder private var validityLabel: some View {
        if let validity {
            let label = Text(validity.text)
                .font(.system(size: 9.5)).monospacedDigit().foregroundStyle(.secondary).fixedSize()
            if let edit = validity.edit {
                Button(action: edit) { label }
                    .buttonStyle(.plain).focusable(false).disabled(actions.disabled).help(validity.help)
            } else {
                label.help(validity.help)
            }
        }
    }

    private func issueLabel(_ issue: Issue) -> some View {
        HStack(spacing: PopupSpacing.compact) {
            Image(systemName: issue == .expired ? "exclamationmark.triangle.fill" : "xmark.circle.fill")
            Text(issue == .expired ? L.tokenExpiredHint : L.accountSuspended)
            Spacer()
        }
        .font(.system(size: 10))
        .foregroundStyle(issue == .expired ? Color.orange : Color.red)
    }

    private func noticeLabel(_ notice: Notice) -> some View {
        HStack(spacing: PopupSpacing.compact) {
            Image(systemName: notice.symbol).font(.system(size: 10, weight: .semibold))
            Text(notice.text)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: PopupSpacing.compact)
        }
        .foregroundStyle(notice.color)
        .padding(.horizontal, PopupSpacing.regular)
        .padding(.vertical, PopupSpacing.compact)
        .background(RoundedRectangle(cornerRadius: 4).fill(notice.color.opacity(0.2)))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(notice.color.opacity(0.42), lineWidth: 1))
        .help(notice.help)
    }

    @ViewBuilder private var summaryLabel: some View {
        switch summary {
        case .none:
            EmptyView()
        case .expired:
            HStack(spacing: 3) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(L.zh ? "已过期" : "Expired")
            }
            .font(.system(size: 10, weight: .medium)).foregroundStyle(CodexStatusPalette.warning)
        case .unread:
            Text(L.zh ? "待读取" : "Unread").font(.system(size: 10)).foregroundStyle(.secondary)
        case .readings(let readings):
            HStack(spacing: 6) {
                ForEach(Array(readings.enumerated()), id: \.offset) { _, reading in
                    HStack(spacing: 2) {
                        if !reading.label.isEmpty {
                            Text(reading.label).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.secondary)
                        }
                        Text(reading.percentText)
                            .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(reading.usedPercent.map { CodexStatusPalette.accountQuotaColor(remainingPercent: 100 - $0) } ?? .secondary)
                    }
                }
            }
        }
    }

    private var deleteTitle: String {
        actions.removeFromList ? (L.zh ? "从本机列表移除" : "Remove from this list") : L.delete
    }

    private var deletePrompt: String {
        actions.removeFromList
            ? (L.zh ? "从本机列表移除 \(actions.accountName)？" : "Remove \(actions.accountName) from this list?")
            : L.confirmDelete(actions.accountName)
    }

    private func confirmDelete() {
        let alert = NSAlert()
        alert.messageText = deletePrompt
        alert.alertStyle = .warning
        alert.addButton(withTitle: deleteTitle)
        alert.addButton(withTitle: L.cancel)
        if PopupModalPresenter.run({ alert.runModal() }) == .alertFirstButtonReturn { actions.delete() }
    }

    @ViewBuilder private var actionButtons: some View {
        if compact {
            Menu {
                Button(L.refreshUsage) { actions.refresh?() }.disabled(actions.refreshing || actions.refresh == nil)
                if let reauthorize = actions.reauthorize { Button(L.reauth, action: reauthorize) }
                Divider()
                Button(deleteTitle, role: .destructive, action: confirmDelete)
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
                    .frame(width: 20, height: 22)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .focusable(false).focusEffectDisabled()
            .help(L.zh ? "账号操作" : "Account actions")
            .accessibilityLabel("\(actions.accountName) · \(L.zh ? "账号操作" : "Account actions")")
        } else {
            Button(action: confirmDelete) { Image(systemName: "trash").font(.system(size: 10)) }
                .buttonStyle(.borderless).focusable(false).foregroundStyle(.secondary)
                .help(deleteTitle).accessibilityLabel(deletePrompt)
            if let refresh = actions.refresh, actions.reauthorize == nil {
                Button(action: refresh) {
                    RefreshIconView(isRefreshing: actions.refreshing, size: 14, fontSize: 10, weight: .medium)
                }
                .buttonStyle(.borderless).focusable(false).foregroundStyle(.secondary)
                .disabled(actions.refreshing).help(L.refreshUsage).accessibilityLabel(L.refreshUsage)
            }
        }
        if let reauthorize = actions.reauthorize {
            Button(L.reauth, action: reauthorize)
                .font(.system(size: 10, weight: .medium)).popupGlassButton(tint: .orange, compact: true)
        } else if let activate = actions.activate {
            Button(action: activate) {
                Text(L.switchBtn)
                    .font(.system(size: 11))
                    .opacity(actions.switching ? 0 : 1)
                    .overlay {
                        if actions.switching {
                            RefreshIconView(isRefreshing: true, size: 12, fontSize: 10, weight: .medium)
                                .accessibilityHidden(true)
                        }
                    }
            }
            .popupGlassButton(tint: PopupLayout.accent, compact: true)
            .accessibilityLabel(actions.switching ? (L.zh ? "切换中" : "Switching") : L.switchBtn)
        }
    }
}

private struct AccountCardBadge<Content: View>: View {
    let color: Color
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 3, content: content)
            .font(.system(size: 9, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .frame(height: 18)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(color.opacity(0.18), lineWidth: 0.5) }
            .fixedSize()
    }
}

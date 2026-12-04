import AppKit
import SwiftUI

struct CodexRadarView: View {
    @Environment(\.popupLiveUpdates) private var liveUpdates
    @EnvironmentObject var language: LanguageSettings
    @ObservedObject var radar = CodexRadarService.shared
    var maximumHeight: CGFloat = 360

    var body: some View {
        let _ = language.identity
        CodexRadarQualityContent(
            report: radar.intelligence,
            isRefreshing: radar.isRefreshing,
            error: radar.lastError,
            maximumHeight: maximumHeight,
            refresh: { Task { await radar.refresh() } },
            openSource: { NSWorkspace.shared.open(radar.homepageURL) }
        )
        .task {
            if liveUpdates, radar.needsVisibleRefresh { await radar.refresh() }
        }
    }
}

struct CodexRadarQualityContent: View {
    @AppStorage("languageOverride") private var chinese = L.systemIsChinese
    let report: CodexRadarIntelligenceReport?
    let isRefreshing: Bool
    let error: String?
    var maximumHeight: CGFloat = 360
    var refresh: () -> Void = {}
    var openSource: () -> Void = {}

    static func panelHeight(rowCount: Int, isPartial: Bool, maximumHeight: CGFloat = 360, hasTestWindow: Bool = false) -> CGFloat {
        RadarScorePanel.panelHeight(rowCount: rowCount, isPartial: isPartial, maximumHeight: maximumHeight, hasTestWindow: hasTestWindow)
    }

    var body: some View {
        let _ = chinese
        RadarScorePanel(
            matrix: CodexRadarPresentation.matrix(from: report?.modelIQ),
            sourceLabel: report?.sourceName ?? L.radarFourTasks,
            sourceName: "Codex Radar", openSourceLabel: L.modelQualityOpenHelp,
            explanation: L.radarScoreMethod(maximumScore: Int(report?.maximumScore ?? 150)),
            selectionCount: report?.selectionCount ?? 0,
            roundCaption: report?.testWindow.map { "\(L.radarTestWindow): \($0)" },
            isPartial: report?.isPartial == true, isRefreshing: isRefreshing, error: error,
            maximumHeight: maximumHeight, refresh: refresh, openSource: openSource
        )
    }
}

struct RadarScorePanel: View {
    // The 9-point test-window line occupies 11 points, plus the stack's 10-point spacing.
    private static let testWindowHeight: CGFloat = 21
    private static let chromeHeight: CGFloat = 75

    static func panelHeight(rowCount: Int, isPartial: Bool, maximumHeight: CGFloat = 360, hasTestWindow: Bool = false) -> CGFloat {
        let partialNoticeHeight: CGFloat = isPartial ? 24 : 0
        return min(max(0, maximumHeight), max(228, CodexRadarTableView.height(rowCount: rowCount) + chromeHeight + partialNoticeHeight + (hasTestWindow ? testWindowHeight : 0)))
    }

    @AppStorage("languageOverride") private var chinese = L.systemIsChinese
    let matrix: CodexRadarMatrix
    let sourceLabel: String
    let sourceName: String
    let openSourceLabel: String
    let explanation: String
    let selectionCount: Int
    let roundCaption: String?
    let isPartial: Bool
    let isRefreshing: Bool
    let error: String?
    var maximumHeight: CGFloat = 360
    var modelWidth: CGFloat = 76
    var minimumTableWidth: CGFloat? = nil
    let refresh: () -> Void
    let openSource: () -> Void
    @State private var showsScoreExplanation = false

    private var tableViewportHeight: CGFloat {
        min(CodexRadarTableView.height(rowCount: matrix.rows.count),
            max(0, maximumHeight - Self.chromeHeight - (isPartial ? 24 : 0) - (roundCaption == nil ? 0 : Self.testWindowHeight)))
    }

    var body: some View {
        let _ = chinese
        VStack(alignment: .leading, spacing: 10) {
            header

            if let roundCaption {
                Text(roundCaption)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .help(roundCaption)
            }

            if isPartial {
                Text(L.radarPartialDataNotice)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if matrix.rows.isEmpty {
                emptyState
            } else {
                table.zIndex(1)
                footer
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    @ViewBuilder private var table: some View {
        if let minimumTableWidth, minimumTableWidth > PopupLayout.columnWidth - 28 {
            ScrollView([.horizontal, .vertical]) {
                CodexRadarTableView(matrix: matrix, modelWidth: modelWidth).frame(minWidth: minimumTableWidth)
            }
            .frame(height: tableViewportHeight)
        } else if tableViewportHeight < CodexRadarTableView.height(rowCount: matrix.rows.count) {
            ScrollView(.vertical) { CodexRadarTableView(matrix: matrix, modelWidth: modelWidth) }
                .frame(height: tableViewportHeight)
        } else {
            CodexRadarTableView(matrix: matrix, modelWidth: modelWidth)
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(RadarQualityStyle.accent)
                .accessibilityHidden(true)
            Text(L.radarScoreTitle)
                .font(.system(size: 13, weight: .medium))
            Text(sourceLabel).font(.system(size: 9)).foregroundStyle(.secondary)
            Button {
                showsScoreExplanation.toggle()
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 10))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .focusEffectDisabled()
            .foregroundStyle(.secondary)
            .help(L.radarScoreExplanationTitle)
            .accessibilityLabel(L.radarScoreExplanationTitle)
            .popover(isPresented: $showsScoreExplanation, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L.radarScoreExplanationTitle)
                        .font(.system(size: 12, weight: .semibold))
                    Text(explanation)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: 240, alignment: .leading)
                .padding(14)
            }
            Spacer(minLength: 0)
            Button(action: refresh) {
                RefreshIconView(isRefreshing: isRefreshing, size: 14, fontSize: 10, weight: .medium)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .focusable(false)
            .focusEffectDisabled()
            .foregroundStyle(.secondary)
            .disabled(isRefreshing)
            .help(L.modelQualityRefreshHelp)
            .accessibilityLabel(L.modelQualityRefreshHelp)
            Button(action: openSource) {
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 10, weight: .medium))
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .focusable(false)
            .focusEffectDisabled()
            .foregroundStyle(.secondary)
            .help(openSourceLabel)
            .accessibilityLabel(openSourceLabel)
        }
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Text(L.radarGradedSelectionCount(scored: matrix.cells.count, total: selectionCount))
                .help(L.radarMatrixNotice)
            Spacer(minLength: 6)
            if error != nil {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(CodexStatusPalette.warning)
                Text(L.radarScoreCached)
                    .foregroundStyle(.secondary)
                    .help(error ?? "")
            } else {
                Text(sourceName)
                    .help(L.radarPublicSummary)
            }
        }
        .font(.system(size: 9))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: isRefreshing ? "ellipsis" : "wifi.exclamationmark")
                    .foregroundStyle(RadarQualityStyle.accent)
                Text(isRefreshing ? L.modelQualityReading : L.modelQualityNoData)
                    .font(.system(size: 11, weight: .medium))
            }
            Text(error ?? explanation)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
    }
}

/// Every catalog model remains visible; the parent bounds the viewport and scrolls tall tables.
struct CodexRadarTableView: View {
    @AppStorage("languageOverride") private var chinese = L.systemIsChinese
    @Environment(\.colorScheme) private var colorScheme
    let matrix: CodexRadarMatrix
    var modelWidth: CGFloat = 76
    static func height(rowCount: Int) -> CGFloat { 20 + CGFloat(rowCount) * 24 }

    var body: some View {
        let _ = chinese
        GeometryReader { geometry in
            let cellWidth = max(0, (geometry.size.width - modelWidth) / CGFloat(max(matrix.columns.count, 1)))
            VStack(spacing: 2) {
                HStack(spacing: 0) {
                    Text(L.zh ? "模型" : "Model")
                        .frame(width: modelWidth, alignment: .leading)
                    ForEach(matrix.columns) { column in
                        Text(column.label).lineLimit(1).minimumScaleFactor(0.72)
                            .frame(width: cellWidth).help(column.id)
                    }
                }
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(height: 18)
                ForEach(matrix.rows) { row in
                    HStack(spacing: 0) {
                        HStack(spacing: 4) {
                            Image(systemName: row.family.symbolName)
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            Text(row.displayName.hasPrefix("GPT-") ? String(row.displayName.dropFirst(4)) : row.displayName)
                                .font(.system(size: 10, weight: .medium))
                                .lineLimit(1).minimumScaleFactor(0.72)
                        }
                        .frame(width: modelWidth, alignment: .leading)
                        .help(rowHelp(for: row))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(row.displayName)
                        ForEach(matrix.columns) { column in
                            score(row.cell(for: column.id), row: row, effort: column.id)
                                .frame(width: cellWidth, height: 22)
                        }
                    }
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color.primary.opacity(0.045)).frame(height: 0.5)
                            .offset(y: 1)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .frame(height: Self.height(rowCount: matrix.rows.count))
    }

    private func score(_ cell: CodexRadarMatrixCell?, row: CodexRadarMatrixRow, effort: String) -> some View {
        let rank = cell.flatMap { matrix.rank(of: $0) }
        let podium = rank.map { $0 <= 3 } ?? false
        return Group {
            if let cell {
                AnimatedMetric(value: cell.score, format: .score)
                .font(.system(size: 11, weight: podium ? .semibold : .regular, design: .rounded))
                .foregroundStyle(podium ? rankColor(rank) : Color.primary.opacity(0.86))
                .lineLimit(1).minimumScaleFactor(0.72)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if podium {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(rankColor(rank).opacity(colorScheme == .dark ? 0.16 : 0.1))
                            .padding(.horizontal, 2)
                    }
                }
                .contentShape(Rectangle())
                .help(CodexRadarPresentation.scoreHelp(for: cell, rank: rank))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L.modelQualityCellAccessibility(
                    model: cell.displayName, score: MetricFormat.score.text(cell.score),
                    coverage: cell.coverageText, rank: rank))
            } else if row.supportedEfforts.contains(effort) {
                Text(L.zh ? "待测" : "TBD")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .help(L.zh ? "\(row.displayName) \(effort)：待测试" : "\(row.displayName) \(effort): not tested")
            } else {
                Text("—").font(.system(size: 11)).foregroundStyle(.tertiary)
                    .help(L.zh ? "\(row.displayName) \(effort)：不支持此档位" : "\(row.displayName) \(effort): unsupported effort")
            }
        }
    }

    private func rowHelp(for row: CodexRadarMatrixRow) -> String {
        guard let average = row.averageScore else {
            return "\(row.displayName) · \(L.zh ? "待测试" : "Not tested")"
        }
        return "\(row.displayName) · \(L.zh ? "各档均分" : "Mean") \(MetricFormat.score.text(average))"
    }

    private func rankColor(_ rank: Int?) -> Color {
        let dark = colorScheme == .dark
        switch rank {
        case 1: return dark ? Color(red: 0.98, green: 0.76, blue: 0.28) : Color(red: 0.66, green: 0.43, blue: 0.03)
        case 2: return dark ? Color(red: 0.72, green: 0.80, blue: 0.92) : Color(red: 0.32, green: 0.40, blue: 0.51)
        case 3: return dark ? Color(red: 0.94, green: 0.63, blue: 0.42) : Color(red: 0.62, green: 0.32, blue: 0.16)
        default: return .secondary
        }
    }
}

enum RadarQualityStyle {
    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(calibratedRed: 0.32, green: 0.80, blue: 0.84, alpha: 1)
            : NSColor(calibratedRed: 0.08, green: 0.45, blue: 0.49, alpha: 1)
    })

    static func effortColor(_ effort: String) -> Color {
        switch effort {
        case "low": return low
        case "medium": return medium
        case "high": return high
        case "xhigh": return xhigh
        case "max": return max
        case "ultra": return ultra
        default: return .secondary
        }
    }

    private static let low = adaptive(light: (0.13, 0.43, 0.30), dark: (0.43, 0.79, 0.59))
    private static let medium = adaptive(light: (0.17, 0.39, 0.69), dark: (0.48, 0.70, 0.97))
    private static let high = adaptive(light: (0.53, 0.37, 0.08), dark: (0.89, 0.74, 0.35))
    private static let xhigh = adaptive(light: (0.68, 0.31, 0.13), dark: (0.98, 0.61, 0.36))
    private static let max = adaptive(light: (0.46, 0.30, 0.72), dark: (0.73, 0.60, 0.98))
    private static let ultra = adaptive(light: (0.66, 0.24, 0.46), dark: (0.95, 0.53, 0.74))

    private static func adaptive(
        light: (Double, Double, Double),
        dark: (Double, Double, Double)
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(calibratedRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        })
    }

}

struct CodexResetWindowTipView: View {
    @EnvironmentObject var language: LanguageSettings
    @ObservedObject private var radar = CodexRadarService.shared
    private let infoAccent = Color.accentColor

    var body: some View {
        let _ = language.identity
        if let resetWindow {
            HStack(spacing: 5) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(infoAccent)
                Text(L.zh ? "速蹬窗口" : "Speedrun")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(infoAccent)
                HStack(spacing: 3) {
                    Circle().fill(CodexStatusPalette.ok).frame(width: 4, height: 4)
                    Text(L.zh ? "已开启" : "Open")
                }
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(CodexStatusPalette.ok)
                if let expectedResetAt = resetWindow.expectedResetAt {
                    Rectangle().fill(.primary.opacity(0.12)).frame(width: 0.5, height: 12)
                        .padding(.horizontal, 2)
                    Text(L.zh ? "预计重置" : "Est. reset")
                        .font(.system(size: 9)).foregroundStyle(.secondary)
                    Text(formattedResetDate(expectedResetAt))
                        .font(.system(size: 10, weight: .medium)).monospacedDigit()
                        .foregroundStyle(.primary)
                        .help("\(L.zh ? "预计重置" : "Expected reset"): \(formattedResetDate(expectedResetAt))")
                        .accessibilityLabel("\(L.zh ? "预计重置" : "Expected reset"): \(formattedResetDate(expectedResetAt))")
                }
                Button {
                    NSWorkspace.shared.open(resetWindow.sourceURL ?? radar.homepageURL)
                } label: {
                    Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .medium))
                        .frame(width: 16, height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false).focusEffectDisabled()
                .foregroundStyle(.secondary)
                .help(L.codexResetWindowSourceHelp)
                .accessibilityLabel(L.codexResetWindowSourceHelp)
            }
            .lineLimit(1)
            .padding(.leading, 8).padding(.trailing, 5).frame(height: 26)
            .popupGlass(radius: PopupControlMetrics.radius, tint: infoAccent.opacity(0.08))
            .overlay {
                RoundedRectangle(cornerRadius: PopupControlMetrics.radius)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.06), .primary.opacity(0.08)],
                                                startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
            .fixedSize(horizontal: true, vertical: false)
            .help(resetWindow.message ?? L.codexResetWindowFallback)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    private var resetWindow: CodexRadarResetWindow? {
        guard let snapshot = radar.snapshot,
              let window = snapshot.window,
              window.isOpen || snapshot.windowOpen == true || snapshot.status?.lowercased() == "open" else {
            return nil
        }
        return window
    }

    private func formattedResetDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: L.zh ? "zh_CN" : "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = L.zh ? "M/d HH:mm" : "MMM d HH:mm"
        return formatter.string(from: date)
    }
}

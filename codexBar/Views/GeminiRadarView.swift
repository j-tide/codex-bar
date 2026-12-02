import AppKit
import SwiftUI

struct GeminiRadarView: View {
    @Environment(\.popupLiveUpdates) private var liveUpdates
    @ObservedObject var service = GeminiRadarService.shared

    var body: some View {
        GeminiRadarContent(report: service.report, refreshing: service.isRefreshing, error: service.lastError,
                           refresh: { Task { await service.refresh() } })
            .task {
                guard liveUpdates else { return }
                while !Task.isCancelled {
                    await service.refresh(force: false)
                    do { try await Task.sleep(for: .seconds(900)) } catch { return }
                }
            }
    }
}

extension GeminiRadarRound {
    @MainActor var matrix: CodexRadarMatrix {
        var efforts: [String] = []
        var cells: [CodexRadarMatrixCell] = []
        let rows = models.map { model in
            var byEffort: [String: CodexRadarMatrixCell] = [:]
            for variant in model.variants {
                if !efforts.contains(variant.effort) { efforts.append(variant.effort) }
                guard let score = variant.score else { continue }
                let cell = CodexRadarMatrixCell(id: variant.id, sourceID: variant.id, rowID: model.id,
                    rowName: model.name, family: .unknown, effort: variant.effort, score: score,
                    entry: CodexRadarModelIQEntry(score: score, model: model.name, reasoningEffort: variant.effort))
                byEffort[variant.effort] = cell
                cells.append(cell)
            }
            return CodexRadarMatrixRow(id: model.id, displayName: model.name, family: .unknown, cellsByEffort: byEffort)
        }
        let ranked = cells.sorted { $0.score == $1.score ? $0.id < $1.id : $0.score > $1.score }
        let columns = efforts.enumerated().map {
            CodexRadarMatrixColumn(id: $0.element, label: $0.element, sortOrder: $0.offset)
        }
        return CodexRadarMatrix(columns: columns, rows: rows, rankedCellIDs: ranked.map(\.id))
    }
}

struct GeminiRadarContent: View {
    let report: GeminiRadarRound?
    let refreshing: Bool
    let error: String?
    let refresh: () -> Void

    private let modelWidth: CGFloat = 116
    private var openSourceLabel: String { L.zh ? "打开 GeminiRadar" : "Open GeminiRadar" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(RadarQualityStyle.accent)
                    .accessibilityHidden(true)
                Text(L.zh ? "模型智商" : "Model intelligence").font(.system(size: 13, weight: .medium))
                Text("GeminiRadar").font(.system(size: 9)).foregroundStyle(.secondary)
                Spacer()
                Button(action: refresh) {
                    RefreshIconView(isRefreshing: refreshing, size: 14, fontSize: 10, weight: .medium)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless).disabled(refreshing)
                .foregroundStyle(.secondary)
                .help(L.modelQualityRefreshHelp)
                .accessibilityLabel(L.modelQualityRefreshHelp)
                Link(destination: URL(string: "https://geminiradar.com/model-iq/")!) {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 10, weight: .medium))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(openSourceLabel)
                .accessibilityLabel(openSourceLabel)
            }
            if let report {
                let matrix = report.matrix
                HStack {
                    Text(report.round.publishedAt.formatted(.dateTime.year().month().day().hour().minute()
                        .locale(Locale(identifier: L.zh ? "zh_CN" : "en"))))
                        .help(report.round.id)
                    Spacer()
                    Text(L.zh ? "满分 \(report.round.scoreMax.formatted())" : "Out of \(report.round.scoreMax.formatted())")
                }.font(.system(size: 10)).foregroundStyle(.secondary)
                ScrollView([.horizontal, .vertical]) {
                    CodexRadarTableView(matrix: matrix, modelWidth: modelWidth)
                        .frame(minWidth: max(PopupLayout.columnWidth - 28, modelWidth + CGFloat(matrix.columns.count) * 35))
                }
                if let error { Text(L.radarScoreCached).font(.caption2).foregroundStyle(.secondary).help(error) }
            } else {
                Text(refreshing ? L.modelQualityReading : L.modelQualityNoData)
                    .font(.caption).foregroundStyle(.secondary).help(error ?? "")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

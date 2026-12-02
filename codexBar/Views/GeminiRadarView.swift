import AppKit
import SwiftUI

struct GeminiRadarView: View {
    @Environment(\.popupLiveUpdates) private var liveUpdates
    @ObservedObject var service = GeminiRadarService.shared
    @EnvironmentObject private var language: LanguageSettings
    var maximumHeight: CGFloat = 275
    private static let sourceURL = URL(string: "https://geminiradar.com/model-iq/")!

    var body: some View {
        let _ = language.identity
        let matrix = service.report?.matrix ?? CodexRadarMatrix(columns: [], rows: [], rankedCellIDs: [])
        let maximumScore = service.report?.round.scoreMax ?? 150
        let roundCaption = service.report.map { report in
            let published = report.round.publishedAt.formatted(.dateTime.year().month().day().hour().minute()
                .locale(Locale(identifier: L.zh ? "zh_CN" : "en")))
            return L.zh ? "发布：\(published) · 满分 \(maximumScore.formatted())" : "Published: \(published) · Out of \(maximumScore.formatted())"
        }
        RadarScorePanel(
            matrix: matrix, sourceLabel: L.radarPublicSummary, sourceName: "GeminiRadar",
            openSourceLabel: L.zh ? "打开 GeminiRadar" : "Open GeminiRadar",
            explanation: L.zh ? "采用 GeminiRadar 公布的模型评分，满分 \(maximumScore.formatted())。" : "Uses published GeminiRadar model scores on a \(maximumScore.formatted())-point scale.",
            selectionCount: service.report?.models.reduce(0) { $0 + $1.variants.count } ?? 0,
            roundCaption: roundCaption, isPartial: false, isRefreshing: service.isRefreshing, error: service.lastError,
            maximumHeight: maximumHeight, modelWidth: 116, minimumTableWidth: 116 + CGFloat(matrix.columns.count) * 35,
            refresh: { Task { await service.refresh() } }, openSource: { NSWorkspace.shared.open(Self.sourceURL) }
        )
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

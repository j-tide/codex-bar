import Foundation
import Testing
@testable import codexAppBar

struct GeminiRadarTests {
    static let sample = Data(#"""
    {"schema":1,"round":{"id":"sample","score_max":150,"published_at":"2026-12-01T12:43:57.966267+00:00"},
     "models":[{"id":"carbon","name":"Gemini 4 Carbon","variants":[{"id":"carbon-medium","effort":"medium","score":137.175}]},
               {"id":"argon","name":"Gemini 4 Argon","variants":[{"id":"argon-new","effort":"new","score":null},{"id":"argon-low","effort":"low","score":0}]}]}
    """#.utf8)

    @Test func publishedRoundKeepsOfficialScaleAndMissingScores() throws {
        let value = try GeminiRadarRound.decode(Self.sample)
        #expect(value.round.scoreMax == 150)
        #expect(value.models.first?.variants.first?.score == 137.175)
        #expect(value.models[1].variants[0].score == nil)
        #expect(value.models[1].variants[1].score == 0)
    }

    @Test func rejectsAnIncompatibleSchema() {
        let changed = String(decoding: Self.sample, as: UTF8.self).replacingOccurrences(of: #""schema":1"#, with: #""schema":2"#)
        #expect(throws: (any Error).self) { try GeminiRadarRound.decode(Data(changed.utf8)) }
    }

    @MainActor @Test func matrixPreservesNewColumnsAndRanksOnlyScoredCells() throws {
        let matrix = try GeminiRadarRound.decode(Self.sample).matrix
        #expect(matrix.columns.map(\.id) == ["medium", "low", "new"])
        #expect(matrix.rows.map(\.displayName) == ["Gemini 4 Carbon", "Gemini 4 Argon"])
        #expect(matrix.rows[1].supportedEfforts == Set(["new", "low"]))
        #expect(matrix.rows[1].cell(for: "new") == nil)
        #expect(matrix.rows[1].cell(for: "low")?.score == 0)
        #expect(matrix.rankedCellIDs == ["carbon-medium", "argon-low"])
    }

    @MainActor @Test func officialBoardFiltersExcludedLegacyModelAndSortsByMeanDescending() throws {
        let payload = Data(#"""
        {
          "schema": 1,
          "round": { "id": "official-order", "score_max": 150, "published_at": "2026-12-03T16:19:47Z" },
          "models": [
            { "id": "gemini-4-hydrogen", "name": "Gemini 4 Hydrogen", "variants": [
              { "id": "h-low", "effort": "low", "score": 92.1 },
              { "id": "h-high", "effort": "high", "score": 131.175 },
              { "id": "h-xhigh", "effort": "xhigh", "score": 137.175 }
            ]},
            { "id": "gemini-4-carbon", "name": "Gemini 4 Carbon", "variants": [
              { "id": "c-low", "effort": "low", "score": 134.8125 },
              { "id": "c-high", "effort": "high", "score": 131.175 }
            ]},
            { "id": "gemini-4-argon", "name": "Gemini 4 Argon", "variants": [
              { "id": "a-low", "effort": "low", "score": null }
            ]},
            { "id": "gemini-3.8-flash", "name": "Gemini 3.8 Flash", "variants": [
              { "id": "f-low", "effort": "low", "score": null }
            ]}
          ]
        }
        """#.utf8)
        let round = try GeminiRadarRound.decode(payload)
        let matrix = round.matrix
        #expect(round.officialBoardModels.map(\.id) == ["gemini-4-hydrogen", "gemini-4-carbon", "gemini-4-argon"])
        #expect(matrix.columns.map(\.id) == ["xhigh", "high", "low"])
        #expect(matrix.columns.map(\.label) == ["xh", "high", "low"])
        #expect(matrix.rows.map(\.displayName) == ["Gemini 4 Carbon", "Gemini 4 Hydrogen", "Gemini 4 Argon"])
    }

    @MainActor @Test func keepsLastGoodRoundWhenSourceChangesOrGoesOffline() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("round.json")
        var fail = false
        let service = GeminiRadarService(cacheURL: url) {
            if fail { return Data("{}".utf8) }
            return Self.sample
        }
        await service.refresh()
        #expect(service.report?.round.id == "sample")
        fail = true
        await service.refresh()
        #expect(service.lastError != nil)
        #expect(service.report?.round.id == "sample")
        let reopened = GeminiRadarService(cacheURL: url, fetch: { throw URLError(.notConnectedToInternet) })
        await reopened.refresh()
        #expect(reopened.report?.round.id == "sample")
        #expect(reopened.lastError != nil)
    }

    @MainActor @Test func changingPagesDoesNotDiscardAnInFlightPublicRound() async {
        var waiting: CheckedContinuation<Data, Never>?
        var calls = 0
        let service = GeminiRadarService(cacheURL: nil, fetch: {
            calls += 1
            return await withCheckedContinuation { waiting = $0 }
        })
        let original = Task { await service.refresh() }
        while waiting == nil { await Task.yield() }
        original.cancel()
        let reopened = Task { await service.refresh(force: false) }
        waiting?.resume(returning: Self.sample)
        await original.value
        await reopened.value
        #expect(calls == 1)
        #expect(service.report?.round.id == "sample")
        #expect(!service.isRefreshing)
    }
}

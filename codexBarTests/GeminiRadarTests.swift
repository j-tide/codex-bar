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
        #expect(matrix.columns.map(\.id) == ["medium", "new", "low"])
        #expect(matrix.rows[1].cell(for: "new") == nil)
        #expect(matrix.rows[1].cell(for: "low")?.score == 0)
        #expect(matrix.rankedCellIDs == ["carbon-medium", "argon-low"])
    }
}

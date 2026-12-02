import Foundation

nonisolated struct GeminiRadarRound: Decodable, Sendable {
    struct Round: Decodable, Sendable {
        let id: String
        let scoreMax: Double
        let publishedAt: Date
        enum CodingKeys: String, CodingKey {
            case id, scoreMax = "score_max", publishedAt = "published_at"
        }
    }
    struct Model: Decodable, Identifiable, Sendable {
        let id: String
        let name: String
        let variants: [Variant]
    }
    struct Variant: Decodable, Identifiable, Sendable {
        let id: String
        let effort: String
        let score: Double?
    }

    let schema: Int
    let round: Round
    let models: [Model]

    static func decode(_ data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            return try Date(value, strategy: .iso8601)
        }
        let result = try decoder.decode(Self.self, from: data)
        guard result.schema == 1, !result.round.id.isEmpty, result.round.scoreMax > 0,
              Set(result.models.map(\.id)).count == result.models.count else { throw CocoaError(.coderInvalidValue) }
        var identifiers = Set<String>()
        for model in result.models {
            var efforts = Set<String>()
            guard !model.id.isEmpty, !model.name.isEmpty else { throw CocoaError(.coderInvalidValue) }
            for variant in model.variants {
                guard !variant.id.isEmpty, !variant.effort.isEmpty, identifiers.insert(variant.id).inserted,
                      efforts.insert(variant.effort).inserted,
                      variant.score.map({ (0...result.round.scoreMax).contains($0) }) ?? true else {
                    throw CocoaError(.coderInvalidValue)
                }
            }
        }
        return result
    }
}

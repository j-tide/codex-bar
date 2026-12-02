import Foundation

nonisolated struct AntigravityUsageEvent: Decodable, Sendable {
    let type: String
    let status: String?
    let stepIndex: Int
    let createdAt: String
    let inputTokens: Int?
    let cacheReadTokens: Int?
    let cacheWriteTokens: Int?
    let outputTokens: Int?

    enum CodingKeys: String, CodingKey {
        case type, status, stepIndex = "step_index", createdAt = "created_at", inputTokens = "input_tokens"
        case cacheReadTokens = "cache_read_tokens", cacheWriteTokens = "cache_write_tokens", outputTokens = "output_tokens"
    }

    var total: Int? {
        let values = [inputTokens, cacheReadTokens, cacheWriteTokens, outputTokens].compactMap { $0 }
        guard !values.isEmpty else { return nil }
        var sum = 0
        for count in values {
            let next = sum.addingReportingOverflow(count)
            guard count >= 0, !next.overflow else { return nil }
            sum = next.partialValue
        }
        return sum
    }

    static func decode(_ line: Data) -> Self? {
        guard line.range(of: Data("PLANNER_RESPONSE".utf8)) != nil,
              let value = try? JSONDecoder().decode(Self.self, from: line),
              value.type == "PLANNER_RESPONSE", value.stepIndex >= 0 else { return nil }
        return value
    }

    var date: Date? { try? Date(createdAt, strategy: .iso8601) }
}

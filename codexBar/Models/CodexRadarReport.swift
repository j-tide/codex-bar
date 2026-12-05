import Foundation

struct CodexRadarSelection: Decodable, Hashable {
    let model: String
    let effort: String

    var key: String { "\(model.utf8.count):\(model)\(effort.utf8.count):\(effort)" }
}

struct CodexRadarTestInterval: Decodable {
    let displayZH: String
    let displayEN: String

    enum CodingKeys: String, CodingKey {
        case displayZH = "display_zh"
        case displayEN = "display_en"
    }
}

struct CodexRadarIntelligenceReport {
    enum Source { case radarBench, fourTasks }

    let modelIQ: CodexRadarModelIQ
    let selectionCount: Int
    let maximumScore: Double
    let isPartial: Bool
    let source: Source
    let testInterval: CodexRadarTestInterval?

}

enum CodexRadarError: Error {
    case invalidResponse
    case httpStatus(Int)
    case staleResponse
}

struct CodexRadarModelIQ: Decodable {
    let latest: CodexRadarModelIQEntry?
    let comparisons: [String: CodexRadarModelIQComparison]

    enum CodingKeys: String, CodingKey {
        case latest
        case comparisons
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        latest = try container.decodeIfPresent(CodexRadarModelIQEntry.self, forKey: .latest)
        comparisons = try container.decodeIfPresent([String: CodexRadarModelIQComparison].self, forKey: .comparisons) ?? [:]
    }

    init(latest: CodexRadarModelIQEntry?, comparisons: [String: CodexRadarModelIQComparison]) {
        self.latest = latest
        self.comparisons = comparisons
    }
}

struct CodexRadarModelIQComparison: Decodable {
    let label: String?
    let model: String?
    let reasoningEffort: String?
    let latest: CodexRadarModelIQEntry?

    enum CodingKeys: String, CodingKey {
        case label
        case model
        case reasoningEffort = "reasoning_effort"
        case latest
    }

    init(label: String?, model: String?, reasoningEffort: String?, latest: CodexRadarModelIQEntry?) {
        self.label = label
        self.model = model
        self.reasoningEffort = reasoningEffort
        self.latest = latest
    }
}

struct CodexRadarModelIQEntry: Decodable {
    let date: String?
    let score: Double?
    let status: String?
    let passed: Int?
    let tasks: Int?
    let model: String?
    let reasoningEffort: String?
    let coverage: Int?
    let requiredTasks: Int?

    enum CodingKeys: String, CodingKey {
        case date
        case score
        case status
        case passed
        case tasks
        case model
        case reasoningEffort = "reasoning_effort"
        case coverage
        case requiredTasks = "required_tasks"
    }

    init(
        date: String? = nil,
        score: Double? = nil,
        status: String? = nil,
        passed: Int? = nil,
        tasks: Int? = nil,
        model: String? = nil,
        reasoningEffort: String? = nil,
        coverage: Int? = nil,
        requiredTasks: Int? = nil
    ) {
        self.date = date
        self.score = score
        self.status = status
        self.passed = passed
        self.tasks = tasks
        self.model = model
        self.reasoningEffort = reasoningEffort
        self.coverage = coverage
        self.requiredTasks = requiredTasks
    }
}

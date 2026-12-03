import Foundation

nonisolated struct NativeOutputSample: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case started
        case generating(Int)
        case completed(tokens: Int?, seconds: Double?)
    }
    let request: String
    let timestamp: Date
    let phase: Phase

    static func antigravity(_ data: Data) -> Self? {
        guard let event = AntigravityUsageEvent.decode(data), let time = event.date else { return nil }
        let phase: Phase
        switch event.status {
        case "RUNNING", "IN_PROGRESS":
            guard let output = event.outputTokens, output >= 0 else { return nil }
            phase = .generating(output)
        case "DONE", nil: phase = .completed(tokens: nil, seconds: nil)
        default: return nil
        }
        return Self(request: String(event.stepIndex), timestamp: time, phase: phase)
    }
}

nonisolated struct CodexOutputSampleReader {
    private var turn: String?
    private var lastCumulative: Int?
    private var responseCount = 0
    private var assistantMessages = 0
    private var output = 0
    private var usedTools = false

    mutating func consume(_ data: Data) -> NativeOutputSample? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["payload"] as? [String: Any], let kind = payload["type"] as? String else { return nil }
        if root["type"] as? String == "response_item" {
            if kind == "message", payload["role"] as? String == "assistant" { assistantMessages += 1 }
            if kind.hasSuffix("_call") || kind.hasSuffix("_call_output") { usedTools = true }
            return nil
        }
        guard root["type"] as? String == "event_msg", let stamp = root["timestamp"] as? String,
              let time = try? Date(stamp, strategy: .iso8601) else { return nil }
        switch kind {
        case "task_started":
            guard let id = payload["turn_id"] as? String else { return nil }
            turn = id
            responseCount = 0
            assistantMessages = 0
            output = 0
            usedTools = false
            return .init(request: id, timestamp: time, phase: .started)
        case "token_count":
            guard turn != nil, let info = payload["info"] as? [String: Any],
                  let total = info["total_token_usage"] as? [String: Any], let cumulative = total["output_tokens"] as? Int,
                  let last = info["last_token_usage"] as? [String: Any], let count = last["output_tokens"] as? Int,
                  cumulative != lastCumulative else { return nil }
            lastCumulative = cumulative
            if count > 0 {
                responseCount += 1
                output = count
            }
            return nil
        case "task_complete", "turn_aborted":
            guard let id = payload["turn_id"] as? String else { return nil }
            let sameTurn = turn == id
            turn = nil
            guard kind == "task_complete", sameTurn, !usedTools, assistantMessages == 1, responseCount == 1, output > 1,
                  let elapsed = payload["duration_ms"] as? Double, let first = payload["time_to_first_token_ms"] as? Double,
                  first >= 0, elapsed > first else {
                return .init(request: id, timestamp: time, phase: .completed(tokens: nil, seconds: nil))
            }
            return .init(request: id, timestamp: time, phase: .completed(tokens: output - 1, seconds: (elapsed - first) / 1000))
        default: return nil
        }
    }
}

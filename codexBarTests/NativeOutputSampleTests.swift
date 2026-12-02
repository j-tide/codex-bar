import Foundation
import Testing
@testable import codexAppBar

struct NativeOutputSampleTests {
    func codex(_ reader: inout CodexOutputSampleReader, _ payload: String, kind: String = "event_msg") -> NativeOutputSample? {
        reader.consume(Data(#"{"type":"\#(kind)","timestamp":"2026-12-02T02:00:00Z","payload":\#(payload)}"#.utf8))
    }

    @Test func oneModelCallCanReportItsCompletedOutputWindow() {
        var reader = CodexOutputSampleReader()
        _ = codex(&reader, #"{"type":"task_started","turn_id":"abc"}"#)
        let counted = #"{"type":"token_count","info":{"last_token_usage":{"output_tokens":61},"total_token_usage":{"output_tokens":1061}}}"#
        _ = codex(&reader, #"{"type":"message","role":"assistant"}"#, kind: "response_item")
        _ = codex(&reader, counted)
        _ = codex(&reader, counted)
        let value = codex(&reader, #"{"type":"task_complete","turn_id":"abc","duration_ms":3000,"time_to_first_token_ms":1000}"#)
        #expect(value?.phase == .completed(tokens: 60, seconds: 2))
    }

    @Test func toolTimeAndInconsistentTurnsNeverProduceGenerationSpeed() {
        var reader = CodexOutputSampleReader()
        _ = codex(&reader, #"{"type":"task_started","turn_id":"abc"}"#)
        _ = codex(&reader, #"{"type":"function_call"}"#, kind: "response_item")
        _ = codex(&reader, #"{"type":"token_count","info":{"last_token_usage":{"output_tokens":20},"total_token_usage":{"output_tokens":20}}}"#)
        #expect(codex(&reader, #"{"type":"task_complete","turn_id":"abc","duration_ms":3000,"time_to_first_token_ms":10}"#)?.phase == .completed(tokens: nil, seconds: nil))
    }

    @Test func finishedAntigravityCountsAloneCannotProduceSpeed() {
        #expect(NativeOutputSample.antigravity(AntigravityUsageTests.line(fields: #""output_tokens":400"#))?.phase == .completed(tokens: nil, seconds: nil))
    }

    @Test func inheritedUsageWithoutAnAssistantResponseHasNoMeasuredRate() {
        var reader = CodexOutputSampleReader()
        _ = codex(&reader, #"{"type":"task_started","turn_id":"new"}"#)
        _ = codex(&reader, #"{"type":"token_count","info":{"last_token_usage":{"output_tokens":70},"total_token_usage":{"output_tokens":70}}}"#)
        #expect(codex(&reader, #"{"type":"task_complete","turn_id":"new","duration_ms":4000,"time_to_first_token_ms":50}"#)?.phase == .completed(tokens: nil, seconds: nil))
    }
}

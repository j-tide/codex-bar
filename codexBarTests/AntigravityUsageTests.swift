import Foundation
import Testing
@testable import codexAppBar

struct AntigravityUsageTests {
    static func line(step: Int = 1, at time: String = "2026-12-02T02:00:00Z", fields: String) -> Data {
        Data(#"{"type":"PLANNER_RESPONSE","step_index":\#(step),"status":"DONE","created_at":"\#(time)",\#(fields)}"#.utf8)
    }

    @Test func countsEachNativeTokenCategoryOnce() throws {
        let line = Self.line(fields: #""input_tokens":20,"output_tokens":8,"cache_read_tokens":12,"cache_write_tokens":2,"reasoning_tokens":3"#)
        let event = try #require(AntigravityUsageEvent.decode(line))
        #expect(event.total == 42)
        #expect(event.outputTokens == 8)
        #expect(event.date != nil)
    }

    @Test func treatsUnknownIndependentlyFromMeasuredZero() {
        #expect(AntigravityUsageEvent.decode(Self.line(fields: #""model_id":"sample""#))?.total == nil)
        #expect(AntigravityUsageEvent.decode(Self.line(fields: #""output_tokens":0"#))?.total == 0)
        #expect(AntigravityUsageEvent.decode(Self.line(fields: #""output_tokens":-1"#))?.total == nil)
    }
}

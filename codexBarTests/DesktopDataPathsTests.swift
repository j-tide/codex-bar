import Foundation
import XCTest
@testable import codexAppBar

final class DesktopDataPathsTests: XCTestCase {
    func testClientDataRootsAreRelativeToTheSuppliedHome() {
        let paths = DesktopDataPaths(home: URL(fileURLWithPath: "/Users/test user", isDirectory: true))
        XCTAssertEqual(paths.codex.path, "/Users/test user/.codex")
        XCTAssertEqual(paths.sessions.path, "/Users/test user/.codex/sessions")
        XCTAssertEqual(paths.hookDirectory.path, "/Users/test user/.codex/codexbar")
        XCTAssertEqual(paths.antigravity.path, "/Users/test user/.gemini/antigravity")
        XCTAssertEqual(paths.brain.path, "/Users/test user/.gemini/antigravity/brain")
    }
}

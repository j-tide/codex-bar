import Foundation
import XCTest
@testable import codexAppBar

final class CompleteLineReaderTests: XCTestCase {
    func testLongLineEmptyRecordBoundedSnapshotAndPartialTailResume() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let long = Data(repeating: 65, count: 300_000)
        let bytes = long + Data("\n\nhello\n".utf8)
        try bytes.write(to: url)
        var lines: [Data] = []
        let offset = try CompleteLineReader.read(url, from: 0, through: UInt64(bytes.count - 2)) { lines.append($0) }
        XCTAssertEqual(lines, [long, Data()])
        XCTAssertEqual(offset, UInt64(long.count + 2))
        lines.removeAll()
        let end = try CompleteLineReader.read(url, from: offset, through: UInt64(bytes.count)) { lines.append($0) }
        XCTAssertEqual(lines, [Data("hello".utf8)])
        XCTAssertEqual(end, UInt64(bytes.count))
        XCTAssertThrowsError(try CompleteLineReader.read(url, from: end, through: end + 1) { _ in XCTFail() })
        XCTAssertThrowsError(try CompleteLineReader.read(url, from: end, through: end - 1) { _ in XCTFail() })
    }
}

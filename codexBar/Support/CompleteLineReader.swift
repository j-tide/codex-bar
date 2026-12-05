import Foundation

/// Visits LF-terminated records in a fixed byte range. Resume at the returned offset
/// to read a partial final record after the writer finishes appending it.
nonisolated enum CompleteLineReader {
    static func read(_ url: URL, from offset: UInt64, through size: UInt64,
                     consume: (Data) -> Void) throws -> UInt64 {
        guard offset <= size else { throw CocoaError(.fileReadCorruptFile) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: offset)

        var cursor = offset
        var completeOffset = offset
        var pending = Data()
        while cursor < size {
            let length = Int(min(size - cursor, 128 * 1024))
            guard let chunk = try handle.read(upToCount: length), !chunk.isEmpty else {
                throw CocoaError(.fileReadUnknown)
            }
            var start = chunk.startIndex
            while let newline = chunk[start...].firstIndex(of: 10) {
                if pending.isEmpty {
                    consume(chunk.subdata(in: start..<newline))
                } else {
                    pending.append(chunk[start..<newline])
                    consume(pending)
                    pending.removeAll(keepingCapacity: true)
                }
                start = chunk.index(after: newline)
                completeOffset = cursor + UInt64(chunk.distance(from: chunk.startIndex, to: start))
            }
            pending.append(chunk[start...])
            cursor += UInt64(chunk.count)
        }
        return completeOffset
    }
}

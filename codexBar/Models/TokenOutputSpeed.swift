import Foundation

nonisolated enum TokenOutputSpeed: Equatable, Sendable {
    case unavailable, idle, waiting
    case live(Double, sessions: Int)
    case last(Double)
}

nonisolated struct TokenOutputMeter: Sendable {
    private struct Point: Sendable { let time: Date; let count: Int }
    private struct Stream: Sendable {
        let request: String
        var points: [Point]
        var touched: Date
    }
    private var streams: [String: Stream] = [:]
    private var previous: (time: Date, speed: Double)?
    private var lastCompletion: Date?

    mutating func observe(session: String, sample: NativeOutputSample, at now: Date) {
        switch sample.phase {
        case .started:
            lastCompletion = nil
            previous = nil
            streams[session] = Stream(request: sample.request, points: [], touched: now)
        case .generating(let count):
            guard count >= 0 else { return }
            var stream = streams[session] ?? Stream(request: sample.request, points: [], touched: now)
            if stream.request != sample.request || stream.points.last.map({ count < $0.count || now.timeIntervalSince($0.time) > 5 }) == true {
                stream = Stream(request: sample.request, points: [], touched: now)
            }
            if let last = stream.points.last, last.time == now { stream.points.removeLast() }
            stream.points.removeAll { now.timeIntervalSince($0.time) > 5 }
            stream.points.append(Point(time: now, count: count))
            stream.touched = now
            streams[session] = stream
        case .completed(let tokens, let seconds):
            if streams[session]?.request == sample.request { streams.removeValue(forKey: session) }
            guard lastCompletion.map({ sample.timestamp >= $0 }) ?? true else { return }
            lastCompletion = sample.timestamp
            if let tokens, let seconds, tokens >= 0, seconds.isFinite, seconds > 0 {
                previous = (sample.timestamp, Double(tokens) / seconds)
            } else { previous = nil }
        }
    }

    mutating func status(at now: Date, sourceAvailable: Bool) -> TokenOutputSpeed {
        guard sourceAvailable else {
            streams.removeAll()
            previous = nil
            lastCompletion = nil
            return .unavailable
        }
        streams = streams.filter { now.timeIntervalSince($0.value.touched) <= 10 }
        if !streams.isEmpty {
            let cutoff = now.addingTimeInterval(-5)
            let series = streams.values.map { $0.points.filter { $0.time >= cutoff } }
            guard let start = series.compactMap({ $0.first?.time }).max(),
                  let end = series.compactMap({ $0.last?.time }).min(), end.timeIntervalSince(start) >= 0.25,
                  series.allSatisfy({ $0.count >= 2 }) else { return .waiting }
            var added = 0.0
            for points in series {
                func count(at boundary: Date) -> Double {
                    guard let upper = points.firstIndex(where: { $0.time >= boundary }) else { return Double(points.last!.count) }
                    let right = points[upper]
                    if right.time == boundary || upper == 0 { return Double(right.count) }
                    let left = points[upper - 1]
                    let fraction = boundary.timeIntervalSince(left.time) / right.time.timeIntervalSince(left.time)
                    return Double(left.count) + Double(right.count - left.count) * fraction
                }
                added += count(at: end) - count(at: start)
            }
            return .live(added / end.timeIntervalSince(start), sessions: series.count)
        }
        if let previous, (0...60).contains(now.timeIntervalSince(previous.time)) { return .last(previous.speed) }
        return lastCompletion != nil ? .idle : .unavailable
    }
}

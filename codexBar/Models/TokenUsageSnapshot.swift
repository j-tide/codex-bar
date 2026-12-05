import Foundation

nonisolated struct TokenUsageWindow: Equatable, Sendable {
    var threadCount: Int
    var totalTokens: Int

    init(threadCount: Int = 0, totalTokens: Int = 0) {
        self.threadCount = threadCount
        self.totalTokens = totalTokens
    }
}

nonisolated struct TokenUsageSnapshot: Sendable {
    let stat: TokenUsageWindow
    let dailyTokens: [String: Int]
    let dailyThreads: [String: Set<String>]

    func windowStat(since: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> TokenUsageWindow {
        let start = UsageDayKey(since, calendar: calendar).string
        let total = dailyTokens.filter { $0.key >= start }.values.reduce(0, +)
        let threads = dailyThreads.filter { $0.key >= start }.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        return TokenUsageWindow(threadCount: threads.count, totalTokens: total)
    }
}

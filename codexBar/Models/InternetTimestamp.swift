import Foundation
import Synchronization

/// Internet timestamps accepted by the legacy wire formats, with optional fractional seconds.
/// ISO8601DateFormatter is mutable. Keep both cached formatters behind one lock.
nonisolated enum InternetTimestamp {
    private static let formatters = Mutex({
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return (fractional: fractional, standard: ISO8601DateFormatter())
    }())

    static func date(from text: String) -> Date? {
        formatters.withLock { $0.fractional.date(from: text) ?? $0.standard.date(from: text) }
    }

    static func string(from date: Date) -> String {
        formatters.withLock { $0.fractional.string(from: date) }
    }
}

import Foundation

/// A calendar-day key shared by usage aggregation, window selection and charts.
nonisolated struct UsageDayKey: Hashable {
    let year: Int
    let month: Int
    let day: Int

    init(_ date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        year = parts.year ?? 1970
        month = parts.month ?? 1
        day = parts.day ?? 1
    }

    var string: String { String(format: "%04d-%02d-%02d", year, month, day) }
}

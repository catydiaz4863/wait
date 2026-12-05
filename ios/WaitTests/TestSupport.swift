import Foundation
@testable import Wait

/// A fixed calendar and clock so tests don't depend on the phone's settings or today's date.
enum TestClock {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    /// Wednesday, Dec 9 2026, 10:00 New York time.
    static let now = date(2026, 12, 9, 10)

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static func day(_ day: Int) -> Date {
        date(2026, 12, day)
    }
}

extension Item {
    static func on(_ day: Int, _ title: String = "Thing", precision: TimePrecision = .day) -> Item {
        var item = Item(title: title)
        item.timePrecision = precision
        item.startAt = TestClock.day(day)
        return item
    }
}

import Foundation

/// Turns a sentence into an item without AI, the same way the editor guesses its
/// chips. Used by Siri when the backend isn't reachable or the words look private.
enum QuickAdd {
    static func item(from text: String, keepPrivate: Bool = false, now: Date, calendar: Calendar) -> Item? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let guess = QuickGuess.guess(trimmed, now: now, calendar: calendar)
        let title = TitleCleanup.clean(trimmed, removingTime: guess.when != nil)

        var item = Item(title: title.isEmpty ? trimmed : title)
        item.kind = guess.kind ?? .task
        item.importance = guess.importance ?? .nice
        item.firmness = item.kind == .plan ? (guess.firmness ?? .flexible) : .flexible
        (guess.when ?? WhenSelection()).apply(to: &item, now: now, calendar: calendar)
        if item.kind == .loop { item.status = .waiting }
        item.keepPrivate = keepPrivate ? true : nil
        return item
    }

    /// What Siri says back: "Added “Laundry” for tomorrow." / "… for Friday at 7:00 PM."
    static func confirmation(_ item: Item, now: Date, calendar: Calendar) -> String {
        let title = "\u{201C}\(item.title)\u{201D}"
        guard let start = item.startAt else { return "Added \(title)." }
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: start)).day ?? 0
        let locale = calendar.locale ?? .current
        let day = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        var when: String
        switch days {
        case 0: when = "today"
        case 1: when = "tomorrow"
        case 2..<7: when = start.formatted(day.weekday(.wide))
        default: when = start.formatted(day.month(.wide).day())
        }
        if item.timePrecision == .exact {
            let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale,
                                        calendar: calendar, timeZone: calendar.timeZone)
            when += " at " + start.formatted(time)
        }
        return "Added \(title) for \(when)."
    }
}

import Foundation

// "Make another vet appointment like this morning's", "where did Sam and I go last month?".
// The chat normally sees only what's open (CaptureMapper.context). When a message looks
// back, the phone searches its own history and sends only the few matches. Things marked
// "Don't send to AI" never leave the phone, but still show in What wait. saw.

/// What the phone looked through for one message, and what it did with it.
struct PastLook: Equatable {
    /// The message it was for.
    var asked: String
    /// How many past things are on this phone (all of them stayed here).
    var searched: Int
    /// The matches that went to AI, keyed by the ref it saw ("p1"), most recent first.
    var sent: [String: Item]
    /// Matches marked "Don't send to AI": never sent, shown only to me.
    var keptOut: [Item]

    /// The sent ones, most recent first.
    var sentItems: [Item] {
        sent.sorted { (Int($0.key.dropFirst()) ?? 0) < (Int($1.key.dropFirst()) ?? 0) }.map(\.value)
    }
}

enum PastPlans {
    static let maxSent = 12
    static let maxKeptOut = 5

    /// Searches my past for this message. Nil when the message doesn't look back
    /// (then nothing past is sent, as before).
    static func look(
        _ text: String, items: [Item], open: [String: Item], now: Date = Date(), calendar: Calendar
    ) -> PastLook? {
        let window = window(in: text, now: now, calendar: calendar)
        guard window != nil || looksBack(text) else { return nil }
        let openIds = Set(open.values.map(\.id))
        let pool = items.filter { isPast($0, now: now, calendar: calendar) && !openIds.contains($0.id) }
        let words = terms(in: text)

        let matches = pool
            .compactMap { item -> (Item, Int)? in
                if let window, !window.contains(day(of: item, calendar: calendar)) { return nil }
                let score = self.score(item, words)
                return words.isEmpty || score > 0 ? (item, score) : nil
            }
            .sorted { a, b in
                a.1 != b.1 ? a.1 > b.1 : day(of: a.0, calendar: calendar) > day(of: b.0, calendar: calendar)
            }
            .map(\.0)

        let sendable = matches.filter { $0.keepPrivate != true }.prefix(maxSent)
            .sorted { day(of: $0, calendar: calendar) > day(of: $1, calendar: calendar) }
        var sent: [String: Item] = [:]
        for (index, item) in sendable.enumerated() { sent["p\(index + 1)"] = item }
        return PastLook(
            asked: text, searched: pool.filter { $0.keepPrivate != true }.count, sent: sent,
            keptOut: Array(matches.filter { $0.keepPrivate == true }.prefix(maxKeptOut)))
    }

    /// Done, dropped, or its day is over.
    static func isPast(_ item: Item, now: Date, calendar: Calendar) -> Bool {
        guard item.deletedAt == nil, item.sessionFor == nil else { return false }
        if item.status == .done || item.status == .dropped { return true }
        if let end = item.endAt ?? item.startAt, item.timePrecision != .none { return end < now }
        return false
    }

    /// When it happened: its day, else when I finished it.
    static func day(of item: Item, calendar: Calendar) -> Date {
        if item.timePrecision != .none, let start = item.startAt { return start }
        return item.completedAt ?? item.updatedAt
    }

    /// How the backend sees a past item: like an open one, plus what happened to it.
    static func status(_ item: Item) -> String {
        switch item.status {
        case .done: return "done"
        case .dropped: return "dropped"
        case .open, .waiting: return "passed"
        }
    }

    // MARK: Reading the message

    /// "like this morning's", "where did we go", "otra vez": the message looks back.
    static func looksBack(_ text: String) -> Bool {
        let folded = fold(text)
        let phrases = [
            "like the ", "like this ", "like that ", "like last ", "like my ", "like our ", "same as ", "same one",
            " again", "did i ", "did we ", "have i ", "have we ", "when was ", "last time", "where did ", "where'd ",
            "who did ", "how many times", "what did i ", "the one we ", "como el ", "como la ", "otra vez",
            "la ultima vez", "fuimos", "donde fui", "cuando fui",
        ]
        return phrases.contains { (" " + folded + " ").contains($0) }
    }

    /// The days a message points at ("last month", "yesterday", "in november"). Nil: any time.
    static func window(in text: String, now: Date, calendar: Calendar) -> DateInterval? {
        let folded = " " + fold(text) + " "
        let today = calendar.startOfDay(for: now)
        func days(_ from: Int, _ to: Int) -> DateInterval? {
            guard let start = calendar.date(byAdding: .day, value: from, to: today),
                  let end = calendar.date(byAdding: .day, value: to, to: today) else { return nil }
            return DateInterval(start: start, end: end)
        }
        func interval(_ unit: Calendar.Component, back: Int) -> DateInterval? {
            guard let date = calendar.date(byAdding: unit, value: -back, to: now) else { return nil }
            return calendar.dateInterval(of: unit, for: date)
        }
        if has(folded, ["this morning", "today", "earlier today", "esta manana", "hoy"]) { return days(0, 1) }
        if has(folded, ["last night", "yesterday", "anoche", "ayer"]) { return days(-1, 0) }
        if has(folded, ["last weekend", "el finde pasado", "el fin de semana pasado"]),
           let lastWeek = calendar.date(byAdding: .day, value: -7, to: now),
           let weekend = calendar.nextWeekend(startingAfter: calendar.startOfDay(for: lastWeek)) {
            return weekend.start < now ? weekend : nil
        }
        if has(folded, ["last week", "la semana pasada"]) { return interval(.weekOfYear, back: 1) }
        if has(folded, ["this week", "esta semana"]) { return interval(.weekOfYear, back: 0) }
        if has(folded, ["last month", "el mes pasado"]) { return interval(.month, back: 1) }
        if has(folded, ["this month", "este mes"]) { return interval(.month, back: 0) }
        if has(folded, ["last year", "el ano pasado"]) { return interval(.year, back: 1) }
        // "in november", "en noviembre": the latest one that has started.
        let english = calendar.monthSymbols.map { fold($0) }
        let spanish = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto",
                       "septiembre", "octubre", "noviembre", "diciembre"]
        // ("may" alone is too common: only "in may", "last may", "en mayo".)
        for month in 1...12 where has(folded, ["in", "last", "during", "en", "durante"].flatMap { lead in
            ["\(lead) \(english[month - 1])", "\(lead) \(spanish[month - 1])"]
        }) {
            var year = calendar.component(.year, from: now)
            if month > calendar.component(.month, from: now) { year -= 1 }
            guard let start = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { continue }
            return calendar.dateInterval(of: .month, for: start)
        }
        return nil
    }

    /// The words worth matching: names, places, what it was ("vet", "sam", "pottery").
    static func terms(in text: String) -> [String] {
        let words = fold(text).components(separatedBy: CharacterSet.alphanumerics.inverted)
        var seen = Set<String>()
        return words.filter { word in
            word.count >= 3 && Int(word) == nil && !stopWords.contains(word) && seen.insert(word).inserted
        }
    }

    /// How many of the words it matches, by title, place and who.
    static func score(_ item: Item, _ words: [String]) -> Int {
        let fields = [item.title, item.location ?? "", item.place?.name ?? ""] + (item.people ?? [])
        let haystack = fold(fields.joined(separator: " "))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 2 }
        return words.filter { word in
            haystack.contains { $0.hasPrefix(word) || (word.hasPrefix($0) && $0.count >= 3) }
        }.count
    }

    private static func has(_ folded: String, _ phrases: [String]) -> Bool {
        phrases.contains { folded.contains(" \($0) ") || folded.contains(" \($0)'") || folded.contains(" \($0)?")
            || folded.contains(" \($0),") || folded.contains(" \($0).") }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "\u{2019}", with: "'")
    }

    /// Question words, time words and filler, in English and Spanish.
    private static let stopWords: Set<String> = [
        "the", "and", "but", "for", "with", "where", "when", "what", "who", "how", "did", "does", "was", "were",
        "have", "has", "had", "this", "that", "these", "those", "like", "same", "again", "another", "one", "ones",
        "make", "add", "book", "put", "set", "copy", "can", "could", "you", "your", "our", "ours", "my", "mine",
        "went", "go", "going", "get", "got", "last", "next", "time", "times", "ago", "earlier", "before", "also",
        "morning", "afternoon", "evening", "night", "tonight", "today", "yesterday", "tomorrow", "week", "weekend",
        "month", "year", "many", "much", "any", "all", "from", "about", "there", "here", "then", "just", "please",
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "mon", "tue", "wed", "thu",
        "fri", "sat", "sun", "january", "february", "march", "april", "may", "june", "july", "august", "september",
        "october", "november", "december", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct",
        "nov", "dec", "noon", "lol", "pls", "hey", "remind", "schedule", "plan", "plans", "thing", "things",
        "que", "como", "donde", "cuando", "quien", "con", "los", "las", "una", "uno", "otra", "otro", "vez",
        "fui", "fuimos", "fue", "hice", "hicimos", "pasado", "pasada", "semana", "mes", "ano", "ayer", "hoy",
        "manana", "anoche", "para", "por", "del", "este", "esta", "ese", "esa", "mismo", "misma", "ultima", "ultimo",
        "enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre", "octubre",
        "noviembre", "diciembre", "lunes", "martes", "miercoles", "jueves", "viernes", "sabado", "domingo",
        "she", "him", "her", "they", "them", "its",
    ]
}

extension PastPlans {
    /// After the chat answers: past plans it mentioned join the answer, and a new thing
    /// copied from one ("like this morning's") gets its exact spot too.
    static func apply(_ look: PastLook, answerRefs: [String], to result: inout CaptureResult) {
        result.pastLook = look
        let mentioned = answerRefs.compactMap { look.sent[$0] }
        for index in result.created.indices {
            guard let source = source(of: result.created[index], among: mentioned) else { continue }
            if result.created[index].place == nil, let place = source.place,
               fold(result.created[index].location ?? "") == fold(source.location ?? "") {
                result.created[index].place = place
            }
            result.copiedFrom[result.created[index].id] = source
        }
        let copied = Set(result.copiedFrom.values.map(\.id))
        for item in mentioned where !copied.contains(item.id) && !result.answerItems.contains(where: { $0.id == item.id }) {
            result.answerItems.append(item)
        }
    }

    /// The past plan a new thing was copied from: same title, or same place.
    static func source(of made: Item, among past: [Item]) -> Item? {
        past.first { fold($0.title) == fold(made.title) }
            ?? past.first { !($0.location ?? "").isEmpty && fold($0.location ?? "") == fold(made.location ?? "") }
    }

    /// What came along from the past plan: "Place", "Address", "Who", "How long".
    static func copied(from past: Item, to made: Item) -> [String] {
        var fields: [String] = []
        if let place = past.location, !place.isEmpty, fold(place) == fold(made.location ?? "") { fields.append("Place") }
        if past.place != nil, past.place == made.place { fields.append("Address") }
        if let people = past.people, !people.isEmpty, Set(people.map(fold)) == Set((made.people ?? []).map(fold)) {
            fields.append("Who")
        }
        if let a = past.startAt, let b = past.endAt, let c = made.startAt, let d = made.endAt, b.timeIntervalSince(a) == d.timeIntervalSince(c) {
            fields.append("How long")
        }
        return fields
    }

    /// "this morning", "yesterday", "Nov 14".
    static func when(_ item: Item, now: Date, calendar: Calendar) -> String {
        let day = self.day(of: item, calendar: calendar)
        if calendar.isDate(day, inSameDayAs: now) {
            let hour = calendar.component(.hour, from: day)
            if item.timePrecision == .exact { return hour < 12 ? "this morning" : hour < 17 ? "this afternoon" : "tonight" }
            return "today"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
            return "yesterday"
        }
        return day.formatted(.dateTime.month(.abbreviated).day())
    }
}

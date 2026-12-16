import AppIntents
import SwiftUI
import WidgetKit

// Home and lock screen widgets: Next up, Today, Agenda and Week glance. They read the
// copy the app saves on this phone (Shared/WaitWidgetData.swift); nothing is fetched.

// MARK: - Options (long-press → Edit Widget)

enum WidgetShow: String, AppEnum {
    case everything, plans, todos

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Show"
    static let caseDisplayRepresentations: [WidgetShow: DisplayRepresentation] = [
        .everything: "Plans and to-dos",
        .plans: "Just plans",
        .todos: "Just to-dos",
    ]
}

enum WidgetAhead: String, AppEnum {
    case today, threeDays, week

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "How far ahead"
    static let caseDisplayRepresentations: [WidgetAhead: DisplayRepresentation] = [
        .today: "Just today",
        .threeDays: "Today + next 3 days",
        .week: "The whole week",
    ]

    var days: Int {
        switch self {
        case .today: return 1
        case .threeDays: return 4
        case .week: return 7
        }
    }
}

struct WaitWidgetOptions: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "wait. widget"
    static let description = IntentDescription("Pick what it shows.")

    @Parameter(title: "Show", default: .everything) var show: WidgetShow
    @Parameter(title: "Work shifts", default: true) var shifts: Bool
    @Parameter(title: "Hide titles", description: "Shows \"Plan · 2 PM\" instead, for privacy.", default: false)
    var hideTitles: Bool

    init() {}
}

struct WaitAgendaOptions: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "wait. agenda"
    static let description = IntentDescription("Pick what it shows and how far ahead.")

    @Parameter(title: "Show", default: .everything) var show: WidgetShow
    @Parameter(title: "Work shifts", default: true) var shifts: Bool
    @Parameter(title: "How far ahead", default: .threeDays) var ahead: WidgetAhead
    @Parameter(title: "Hide titles", description: "Shows \"Plan · 2 PM\" instead, for privacy.", default: false)
    var hideTitles: Bool

    init() {}
}

// MARK: - Timeline

struct WaitWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WaitWidgetData.Snapshot
    var show: WidgetShow = .everything
    var shifts = true
    var hideTitles = false
    var days = 4

    var accent: Color { WidgetLook.color(snapshot.accent) }

    func shows(_ entry: WaitWidgetData.Entry) -> Bool {
        switch entry.kind {
        case .shift: return shifts
        case .plan: return show != .todos
        case .todo: return show != .plans
        }
    }

    func title(_ entry: WaitWidgetData.Entry) -> String {
        guard hideTitles else { return entry.title }
        switch entry.kind {
        case .plan: return "Plan"
        case .todo: return "To-do"
        case .shift: return "Work"
        }
    }

    var next: [WaitWidgetData.Entry] { WaitWidgetData.next(snapshot, at: date).filter(shows) }

    static let sample = WaitWidgetEntry(date: Date(), snapshot: WidgetLook.sample)
}

struct WaitOptionsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WaitWidgetEntry { .sample }

    func snapshot(for configuration: WaitWidgetOptions, in context: Context) async -> WaitWidgetEntry {
        let saved = WaitWidgetData.load()
        return entry(saved.entries.isEmpty && context.isPreview ? WidgetLook.sample : saved, Date(), configuration)
    }

    func timeline(for configuration: WaitWidgetOptions, in context: Context) async -> Timeline<WaitWidgetEntry> {
        let saved = WaitWidgetData.load()
        return HomeWidgetsTimeline.make { entry(saved, $0, configuration) }
    }

    private func entry(_ snapshot: WaitWidgetData.Snapshot, _ date: Date, _ options: WaitWidgetOptions) -> WaitWidgetEntry {
        WaitWidgetEntry(date: date, snapshot: snapshot, show: options.show, shifts: options.shifts,
                        hideTitles: options.hideTitles)
    }
}

struct WaitAgendaProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WaitWidgetEntry { .sample }

    func snapshot(for configuration: WaitAgendaOptions, in context: Context) async -> WaitWidgetEntry {
        let saved = WaitWidgetData.load()
        return entry(saved.entries.isEmpty && context.isPreview ? WidgetLook.sample : saved, Date(), configuration)
    }

    func timeline(for configuration: WaitAgendaOptions, in context: Context) async -> Timeline<WaitWidgetEntry> {
        let saved = WaitWidgetData.load()
        return HomeWidgetsTimeline.make { entry(saved, $0, configuration) }
    }

    private func entry(_ snapshot: WaitWidgetData.Snapshot, _ date: Date, _ options: WaitAgendaOptions) -> WaitWidgetEntry {
        WaitWidgetEntry(date: date, snapshot: snapshot, show: options.show, shifts: options.shifts,
                        hideTitles: options.hideTitles, days: options.ahead.days)
    }
}

enum HomeWidgetsTimeline {
    /// One entry now, then one at each start and end in the next day, and midnight.
    static func make(_ entry: (Date) -> WaitWidgetEntry) -> Timeline<WaitWidgetEntry> {
        let now = Date()
        let snapshot = WaitWidgetData.load()
        let times = [now] + WaitWidgetData.refreshTimes(snapshot, after: now, calendar: .current)
        return Timeline(entries: times.map(entry), policy: .atEnd)
    }
}

// MARK: - The widgets

struct WaitNextWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "WaitNext", intent: WaitWidgetOptions.self, provider: WaitOptionsProvider()) { entry in
            NextUpView(entry: entry)
        }
        .configurationDisplayName("Next up")
        .description("What's next and how long till. Medium adds the two after it.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct WaitTodayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "WaitToday", intent: WaitWidgetOptions.self, provider: WaitOptionsProvider()) { entry in
            TodayCountView(entry: entry)
        }
        .configurationDisplayName("Today")
        .description("How many things are left today. No list.")
        .supportedFamilies([.systemSmall])
    }
}

struct WaitAgendaWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "WaitAgenda", intent: WaitAgendaOptions.self, provider: WaitAgendaProvider()) { entry in
            AgendaView(entry: entry)
        }
        .configurationDisplayName("Agenda")
        .description("Today and the next few days as a list. Check off to-dos right there.")
        .supportedFamilies([.systemLarge])
    }
}

struct WaitWeekWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "WaitWeek", intent: WaitWidgetOptions.self, provider: WaitOptionsProvider()) { entry in
            WeekView(entry: entry)
        }
        .configurationDisplayName("Week glance")
        .description("How busy each day is this week. No titles, so it's private.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - Look

enum WidgetLook {
    static func color(_ hex: Int) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255)
    }

    static let todo = Color(red: 0.48, green: 0.70, blue: 0.48)
    static let shift = Color(red: 0.56, green: 0.66, blue: 0.79)
    static let must = Color(red: 0.89, green: 0.61, blue: 0.24)

    static func bar(_ entry: WaitWidgetData.Entry, accent: Color) -> Color {
        switch entry.kind {
        case .shift: return shift
        case .todo: return entry.must ? must : todo
        case .plan: return entry.must ? must : accent
        }
    }

    /// "2:00 PM", "2:00 – 4:00 PM", "All day", "Anytime".
    static func when(_ entry: WaitWidgetData.Entry) -> String {
        if entry.allDay { return "All day" }
        guard let start = entry.start else { return "Anytime" }
        let from = start.formatted(date: .omitted, time: .shortened)
        guard let end = entry.end, end > start else { return from }
        return "\(from) – \(end.formatted(date: .omitted, time: .shortened))"
    }

    static let sample: WaitWidgetData.Snapshot = {
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        func at(_ day: Date, _ minutes: Double) -> Date { day.addingTimeInterval(minutes * 60) }
        return WaitWidgetData.Snapshot(
            made: now,
            entries: [
                .init(id: "1", title: "Dentist", kind: .plan, day: today, start: now.addingTimeInterval(25 * 60),
                      place: "Smile Dental", must: true),
                .init(id: "2", title: "Nails", kind: .plan, day: today, start: now.addingTimeInterval(3 * 3600)),
                .init(id: "3", title: "Laundry", kind: .todo, day: today),
                .init(id: "4", title: "ADHD follow-up", kind: .plan, day: tomorrow, start: at(tomorrow, 11 * 60)),
            ],
            done: [WaitWidgetData.dayKey(now, calendar: calendar): 2],
            week: [],
            accent: 0x9D5F6B)
    }()
}

private struct Tag: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.heavy))
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

private struct Row: View {
    let entry: WaitWidgetEntry
    let item: WaitWidgetData.Entry
    var checkable = false

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(WidgetLook.bar(item, accent: entry.accent))
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title(item))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text([WidgetLook.when(item), entry.hideTitles ? nil : item.place].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            // Done right on the widget: runs in the app, like a big card's button.
            if checkable && item.kind == .todo && !item.fromPhone {
                Button(intent: WaitCardButton(itemID: item.id, action: WaitCardButtons.done)) {
                    Image(systemName: "circle")
                        .font(.title3)
                        .foregroundStyle(entry.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Next up

struct NextUpView: View {
    let entry: WaitWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular: rectangular
            case .accessoryCircular: circular
            case .accessoryInline: inline
            case .systemMedium: medium
            default: small
            }
        }
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    private var first: WaitWidgetData.Entry? { entry.next.first }

    @ViewBuilder private func headline(_ item: WaitWidgetData.Entry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if let start = item.start, start > entry.date {
                HStack(spacing: 3) {
                    Tag(text: "Next · in", color: entry.accent)
                    Text(start, style: .relative)
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(entry.accent)
                        .lineLimit(1)
                }
            } else {
                Tag(text: "Now", color: entry.accent)
            }
            Text(entry.title(item))
                .font(.title3.weight(.bold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(WidgetLook.when(item))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let place = item.place, !entry.hideTitles {
                Text(place).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private var nothing: some View {
        VStack(alignment: .leading, spacing: 4) {
            Tag(text: "Next", color: entry.accent)
            Text("Nothing next ✨").font(.headline)
            Text("Enjoy the quiet.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let first {
                headline(first)
                Spacer(minLength: 0)
                if let then = entry.next.dropFirst().first {
                    Text("then: \(entry.title(then)) \(then.start?.formatted(date: .omitted, time: .shortened) ?? "")")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                nothing
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            Group {
                if let first { headline(first) } else { nothing }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Tag(text: "Later", color: .secondary)
                let later = Array(entry.next.dropFirst().prefix(2))
                if later.isEmpty {
                    Text("Nothing else today").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(later) { Row(entry: entry, item: $0) }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let first, let start = first.start {
                HStack(spacing: 4) {
                    Text("⏳ \(entry.title(first))").font(.headline).lineLimit(1)
                }
                Text(start, style: .relative).font(.caption).lineLimit(1)
                Text([WidgetLook.when(first), entry.hideTitles ? nil : first.place].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .lineLimit(1)
            } else {
                Text("wait.").font(.headline)
                Text("Nothing next ✨").font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var circular: some View {
        Group {
            if let first, let start = first.start, start > entry.date {
                // Fills down over the last hour before it starts.
                ProgressView(timerInterval: max(entry.date, start.addingTimeInterval(-3600))...start,
                             countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    Text(start, format: .dateTime.hour().minute())
                        .font(.system(size: 11, weight: .bold))
                        .minimumScaleFactor(0.6)
                }
                .progressViewStyle(.circular)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Text(first == nil ? "✨" : "Now").font(.caption.weight(.bold))
                }
            }
        }
    }

    private var inline: some View {
        Group {
            if let first, let start = first.start {
                Text("\(entry.title(first)) at \(start.formatted(date: .omitted, time: .shortened))")
            } else {
                Text("Nothing next ✨")
            }
        }
    }
}

// MARK: - Today

struct TodayCountView: View {
    let entry: WaitWidgetEntry

    var body: some View {
        let count = WaitWidgetData.today(entry.snapshot, at: entry.date, calendar: .current)
        let left = entry.snapshot.entries.filter {
            $0.kind != .shift && entry.shows($0)
                && Calendar.current.isDate($0.day, inSameDayAs: entry.date) && !WaitWidgetData.isOver($0, at: entry.date)
        }.count
        let total = max(left + count.done, 1)
        VStack(alignment: .leading, spacing: 4) {
            Tag(text: "Today", color: entry.accent)
            Text("\(left)")
                .font(.system(size: 44, weight: .heavy, design: .rounded))
            Text(left == 1 ? "thing left" : "things left")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                ForEach(0..<min(total, 8), id: \.self) { index in
                    Capsule()
                        .fill(index < Int((Double(count.done) / Double(total) * Double(min(total, 8))).rounded())
                              ? entry.accent : Color.secondary.opacity(0.2))
                        .frame(height: 6)
                }
            }
            if count.done > 0 {
                Text("\(count.done) done ✨").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }
}

// MARK: - Agenda

struct AgendaView: View {
    let entry: WaitWidgetEntry
    private let maxRows = 9

    var body: some View {
        let days = WaitWidgetData.agenda(entry.snapshot, at: entry.date, days: entry.days, calendar: .current)
            .map { ($0.day, $0.entries.filter(entry.shows)) }
            .filter { !$0.1.isEmpty }
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Tag(text: entry.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
                    color: entry.accent)
                Spacer()
                Text("wait.").font(.caption.weight(.bold)).foregroundStyle(entry.accent)
            }
            if days.isEmpty {
                Spacer()
                Text("Nothing planned ✨").font(.headline).frame(maxWidth: .infinity)
                Text("Hold the wait. button to add something.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(Array(limited(days).enumerated()), id: \.offset) { _, group in
                    Text(dayName(group.0))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                    ForEach(group.1) { Row(entry: entry, item: $0, checkable: true) }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    /// Fits the widget: rows run out before days do.
    private func limited(_ days: [(Date, [WaitWidgetData.Entry])]) -> [(Date, [WaitWidgetData.Entry])] {
        var left = maxRows
        var result: [(Date, [WaitWidgetData.Entry])] = []
        for (day, entries) in days where left > 1 {
            let take = Array(entries.prefix(left - 1))
            result.append((day, take))
            left -= take.count + 1
        }
        return result
    }

    private func dayName(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "TODAY" }
        if calendar.isDateInTomorrow(day) { return "TOMORROW" }
        return day.formatted(.dateTime.weekday(.wide)).uppercased()
    }
}

// MARK: - Week glance

struct WeekView: View {
    let entry: WaitWidgetEntry

    var body: some View {
        let calendar = Calendar.current
        let days = WaitWidgetData.week(entry.snapshot, at: entry.date, calendar: calendar)
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Tag(text: "This week", color: entry.accent)
                Spacer()
                if let first = days.first, let last = days.last {
                    Text("\(first.day.formatted(.dateTime.month(.abbreviated).day()))–\(last.day.formatted(.dateTime.day()))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 6) {
                ForEach(days, id: \.day) { day in
                    let today = calendar.isDate(day.day, inSameDayAs: entry.date)
                    VStack(spacing: 4) {
                        Text(day.day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                        Text(day.day.formatted(.dateTime.day()))
                            .font(.subheadline.weight(.bold))
                        if day.shift && entry.shifts { bar(WidgetLook.shift) }
                        if entry.show != .todos {
                            ForEach(0..<min(day.plans, 3), id: \.self) { _ in bar(entry.accent) }
                        }
                        if entry.show != .plans {
                            ForEach(0..<min(day.todos, 3), id: \.self) { _ in bar(WidgetLook.todo) }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 10).fill(today ? entry.accent.opacity(0.15) : .clear))
                }
            }
        }
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    private func bar(_ color: Color) -> some View {
        Capsule().fill(color).frame(width: 22, height: 5)
    }
}

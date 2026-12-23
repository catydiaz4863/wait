import SwiftUI

/// "Let me check" (56.1): pick the day they asked about, see it in one card, answer in a
/// tap. The answer opens the share sheet (Messages, WhatsApp…) with the words ready:
/// only those words are sent, and only if you send them. Your day stays on this phone.
struct LetMeCheckView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ItemStore.self) private var store
    @State private var picked: Date
    private let now: Date

    init(now: Date = Date(), day: Date? = nil) {
        self.now = now
        let start = Calendar.current.startOfDay(for: day ?? now)
        _picked = State(initialValue: start)
    }

    var body: some View {
        let calendar = Calendar.current
        let phone = FreeTimeShare.calendarCounts ? store.phoneBusy : []
        let day = LetMeCheck.check(picked, items: store.items, schedules: store.typedSchedules, phone: phone,
                                   now: now, calendar: calendar)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Which day did they ask about?")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                    dayChips(calendar)
                    card(day, calendar: calendar)
                    answers(day, calendar: calendar, phone: phone)
                    Text("Your day stays on this phone. Only the answer you send goes to them.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Let me check")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.primary)
    }

    private func dayChips(_ calendar: Calendar) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(LetMeCheck.days(now: now, calendar: calendar), id: \.self) { day in
                    let on = calendar.isDate(day, inSameDayAs: picked)
                    Button {
                        withAnimation(.snappy) { picked = day }
                        Haptics.tap()
                    } label: {
                        Text(LetMeCheck.chip(day, now: now, calendar: calendar))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(on ? Theme.primary : Theme.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private func card(_ day: LetMeCheck.Day, calendar: Calendar) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.title3.weight(.bold))
                Spacer()
                Text(day.headline)
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(day.isFree ? Theme.success : Theme.secondaryText)
            }
            if day.lines.isEmpty {
                Text("Nothing on yet.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            ForEach(day.lines) { line in
                HStack(alignment: .top, spacing: 10) {
                    Text(line.emoji).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.title).font(.subheadline.weight(.semibold))
                        if let detail = line.detail {
                            Text(detail).font(.caption).foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
            }
            if day.free.count > 1 {
                Text("Free " + day.free.map { FreeTime.range($0, calendar: calendar) }.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func answers(_ day: LetMeCheck.Day, calendar: Calendar, phone: [Item]) -> some View {
        let longest = day.free.max { $0.minutes < $1.minutes }
        let other = LetMeCheck.nextOther(after: day.date, items: store.items, schedules: store.typedSchedules,
                                         phone: phone, now: now, calendar: calendar)
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                if let longest {
                    answer("I'm free \(FreeTime.range(longest, calendar: calendar))", .free(longest), day: day, main: true)
                }
                answer("Maybe", .maybe, day: day, main: longest == nil)
            }
            HStack(spacing: 8) {
                answer("Can't", .cant, day: day)
                answer("Suggest another time", .another(other), day: day)
            }
        }
    }

    private func answer(_ title: String, _ kind: LetMeCheck.Answer, day: LetMeCheck.Day, main: Bool = false) -> some View {
        let text = LetMeCheck.message(kind, day: day.date, now: now, calendar: .current)
        return ShareLink(item: text) {
            Text(title)
                .font((main ? Font.body : Font.subheadline).weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, main ? 13 : 10)
                .foregroundStyle(main ? Theme.onPrimary : Theme.text)
                .background(main ? Theme.primary : Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens a message: \(text)")
    }
}

/// On Home (56.1): a slim line, never in the way.
struct LetMeCheckLine: View {
    @State private var open = false

    var body: some View {
        Section {
            HStack(spacing: 10) {
                Text("Someone asked you to hang out?")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 4)
                Button("Let me check") {
                    open = true
                    Haptics.tap()
                }
                .font(.subheadline.weight(.bold))
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
            }
            .listRowBackground(Theme.surface)
        }
        .sheet(isPresented: $open) {
            LetMeCheckView()
                .environment(ItemStore.shared)
                .presentationDetents([.large])
        }
    }
}

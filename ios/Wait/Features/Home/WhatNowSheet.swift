import SwiftUI

/// "✨" at the end of Home's filter chips: every day or only on free days (Settings →
/// How you plan). The chat has "✨ What should I do?" every day as a starter.
/// With no filters in that row it says what it does: "✨ What should I do?" (39.1).
struct WhatNowButton: View {
    var wide = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if wide {
                Text("✨ What should I do?")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .background(Theme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1.5))
            } else {
                Text("✨")
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(WhatNowSheet.sparkle, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.primary.opacity(0.15)))
            }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("What should I do?")
        .accessibilityHint("Shows one idea at a time. Nothing changes until you pick.")
    }
}

/// The sheet: pick ⭐ Something that matters or a mood, see one idea, then Do it now or
/// Another one. Close it any time; nothing is saved and nothing nags after.
/// As `.card`, the same moods right on Home on a free day, with Not now.
struct WhatNowSheet: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// My items, with Home's Personal/Work/School filter already applied.
    let items: [Item]
    /// Moods are personal: only when Home shows everything or Personal.
    let showsMoods: Bool
    let now: Date
    /// "Talk it through": from Home it opens the chat; in the chat it just asks there.
    var onTalk: (() -> Void)?
    /// The sheet, or the free-day card right on Home.
    var style: Style

    enum Style { case sheet, card }

    enum Choice: Hashable {
        case matters
        case mood(Ideas.Mood)
    }

    init(items: [Item], showsMoods: Bool, now: Date, style: Style = .sheet, onTalk: (() -> Void)? = nil) {
        self.items = items
        self.showsMoods = showsMoods
        self.now = now
        self.style = style
        self.onTalk = onTalk
        // The sheet opens on ⭐; the card waits for me to pick a mood.
        _choice = State(initialValue: style == .sheet ? .matters : nil)
    }

    @AppStorage(Ideas.offMoodsKey) private var offMoods = ""
    @AppStorage(Ideas.alwaysKey) private var always = false
    @AppStorage(Ideas.hiddenKey) private var hiddenDay = ""
    @State private var choice: Choice?
    /// The card just put something on my day.
    @State private var addedTitle: String?
    @State private var counts = Ideas.counts()
    /// What "Another one" passed on, this time only.
    @State private var shown: Set<String> = []
    @State private var friends = Friends.shared
    @State private var freeToo: [Ideas.FreeToo] = []

    /// A soft gold glow into the theme's soft color: the look of a suggestion.
    /// Computed, so it follows the theme and dark mode.
    static var sparkle: LinearGradient {
        LinearGradient(colors: [Color(red: 1, green: 0.8, blue: 0.35).opacity(0.3), Theme.primarySoft],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var calendar: Calendar { .current }

    var body: some View {
        switch style {
        case .sheet: sheet.onAppear { TipLog.markUsed(.whatNow) }
        case .card: freeDayCard
        }
    }

    private var sheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("✨ What are you up for?")
                    .font(.title2.weight(.bold))
                chips
                card
                footer
            }
            .padding(20)
        }
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task(id: stretch?.start) { await loadFreeToo() }
    }

    /// "💡 Free afternoon · 1 – 6 PM · what are you in the mood for?" On Home, on its own,
    /// only on a free day. ✕ hides it until tomorrow.
    @ViewBuilder
    private var freeDayCard: some View {
        if let stretch {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("💡 \(Ideas.title(stretch, calendar: calendar))")
                            .font(.headline)
                        Text(stretch.start.formatted(date: .omitted, time: .shortened) + " – "
                             + stretch.end.formatted(date: .omitted, time: .shortened))
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                        Spacer()
                        Button {
                            withAnimation { hiddenDay = Habits.dayKey(now, calendar: calendar) }
                            Haptics.light()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.secondaryText)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Not today")
                    }
                    Text("What are you in the mood for?")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                    chips
                    if let addedTitle {
                        Text("✅ \(addedTitle) is on your day.")
                            .font(.subheadline.weight(.semibold))
                    } else if choice != nil {
                        card
                    }
                }
                .padding(.vertical, 6)
                .foregroundStyle(Theme.text)
                .listRowBackground(Theme.surface)
                .task(id: stretch.start) { await loadFreeToo() }
            }
        }
    }

    // MARK: - Pieces

    private var moods: [Ideas.Mood] {
        guard showsMoods else { return [] }
        return Ideas.order(counts, getAhead: SetupAnswers.current().areasOn, off: Ideas.offMoods(offMoods))
    }

    private var chips: some View {
        FlowChips(spacing: 8) {
            if style == .sheet {
                chip("⭐ Something that matters", .matters)
            }
            ForEach(moods) { mood in
                chip(mood.label, .mood(mood))
            }
        }
    }

    private func chip(_ label: String, _ option: Choice) -> some View {
        let selected = choice == option
        return Button {
            guard !selected else { return }
            withAnimation(.snappy) {
                choice = option
                shown = []
                addedTitle = nil
            }
            if case .mood(let mood) = option {
                Ideas.picked(mood)
                counts = Ideas.counts()
            }
            Haptics.light()
        } label: {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(selected ? Theme.primary : Theme.surface, in: Capsule())
                .foregroundStyle(selected ? Theme.onPrimary : Theme.text)
                .overlay(Capsule().strokeBorder(Theme.primary.opacity(selected ? 0 : 0.2)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var card: some View {
        switch choice {
        case nil:
            EmptyView()
        case .matters:
            if let pick = Ideas.matters(items, shown: shown, now: now, hours: store.dayHours(now: now),
                                         calendar: calendar) {
                suggestion(title: pick.item.title, detail: mattersDetail(pick), doLabel: "Do it now",
                           onDo: { doNow(pick) }, onAnother: { another(pick.item.id) })
            } else {
                empty(shown.isEmpty ? "Nothing important waiting. Nice. 🎉" : "That's all the important stuff for now.")
            }
        case .mood(let mood):
            if let stretch {
                let ideas = Ideas.ideas(for: mood, from: sources, in: stretch, busy: extraBusy, now: now,
                                        calendar: calendar)
                if let idea = ideas.first(where: { !shown.contains($0.id) }) {
                    suggestion(title: idea.text, detail: ideaDetail(idea), doLabel: doLabel(idea.at),
                               onDo: { add(idea) }, onAnother: { another(idea.id) })
                } else if ideas.isEmpty {
                    empty(mood == .getAhead
                          ? "Nothing to get ahead on. Add due dates to school or work stuff and it shows up here."
                          : "Nothing here yet. Add places, shows or errands to your lists and ideas show up here.")
                } else {
                    empty("That's all I've got for \(mood.label) right now.")
                }
            } else {
                empty("No free time left today. Try ⭐ Something that matters.")
            }
        }
    }

    /// The ✨ card: what, why, and two clear words.
    private func suggestion(title: String, detail: String, doLabel: String,
                            onDo: @escaping () -> Void, onAnother: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .lineLimit(3)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) {
                Button(action: onDo) {
                    Text(doLabel)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Theme.primary, in: Capsule())
                        .foregroundStyle(Theme.onPrimary)
                }
                Button(action: onAnother) {
                    Text(style == .sheet ? "Another one" : "Not now")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Theme.surface, in: Capsule())
                        .foregroundStyle(Theme.text)
                        .overlay(Capsule().strokeBorder(Theme.primary.opacity(0.2)))
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Self.sparkle, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .transition(.opacity)
        .id(title)
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.secondaryText)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                dismiss()
                if let onTalk { onTalk() } else { AppRouter.shared.capture = CaptureRequest(start: .whatNow) }
            } label: {
                Text(Ideas.isBusy(items, now: now, calendar: calendar)
                     ? "💬 Too much? Talk it through →" : "💬 Talk it through instead →")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.primary)
            }
            .buttonStyle(.borderless)
            Text("Close it any time. Nothing nags you after.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        }
    }

    // MARK: - Words

    /// "Takes about 10 minutes · It's due today."
    private func mattersDetail(_ pick: PickThree.Pick) -> String {
        var line = "Takes about \(minutes(pick.minutes))"
        if let next = Today.next(store.items + store.phoneEvents, now: now), next.id != pick.item.id,
           let start = next.startAt, start > now, start.timeIntervalSince(now) < 2 * 3600 {
            line += " · you have \(minutes(Int(start.timeIntervalSince(now) / 60))) before \(next.title)"
        } else {
            line += " · " + pick.why
        }
        return line
    }

    /// "Takes about 1 hour · 3:00 PM · Groceries · eggs, milk +2"
    private func ideaDetail(_ idea: Ideas.Idea) -> String {
        var parts = ["Takes about \(minutes(idea.minutes))"]
        if !startsNow(idea.at) { parts.append(idea.at.formatted(date: .omitted, time: .shortened)) }
        if let detail = idea.detail { parts.append(detail) }
        return parts.joined(separator: " · ")
    }

    private func minutes(_ count: Int) -> String {
        if count >= 60, count % 60 == 0 { return count == 60 ? "1 hour" : "\(count / 60) hours" }
        return count == 1 ? "1 minute" : "\(count) minutes"
    }

    private func startsNow(_ at: Date) -> Bool { at.timeIntervalSince(now) < 20 * 60 }

    private func doLabel(_ at: Date) -> String {
        startsNow(at) ? "Do it now" : "Add at " + at.formatted(date: .omitted, time: .shortened)
    }

    // MARK: - Data

    private var extraBusy: [Item] { Self.extraBusy(store, now: now, calendar: calendar) }

    /// Calendar events, work or school hours and habit times today: busy too.
    static func extraBusy(_ store: ItemStore, now: Date, calendar: Calendar) -> [Item] {
        let from = calendar.startOfDay(for: now)
        let to = calendar.date(byAdding: .day, value: 1, to: from) ?? now
        return store.phoneBusy
            + Schedules.busyItems(store.typedSchedules, from: from, to: to, calendar: calendar)
            + Habits.busyItems(store.habits, from: from, to: to, calendar: calendar)
    }

    /// Not swamped, with 3+ free hours left (or test mode says pretend).
    static func isFreeDay(_ store: ItemStore, now: Date, calendar: Calendar = .current) -> Bool {
        UserDefaults.standard.bool(forKey: Ideas.alwaysKey)
            || Ideas.isFreeDay(store.items, busy: extraBusy(store, now: now, calendar: calendar),
                               hours: store.dayHours(now: now), now: now, calendar: calendar)
    }

    /// The sheet: the next free stretch today, busy day or not. The card: the day's big
    /// free stretch.
    private var stretch: Ideas.Stretch? {
        let hours = store.dayHours(now: now)
        let found = style == .sheet
            ? Ideas.nextStretch(store.items, busy: extraBusy, hours: hours, now: now, calendar: calendar)
            : Ideas.freeDayStretch(store.items, busy: extraBusy, hours: hours, now: now, calendar: calendar)
        return found ?? (always ? Ideas.testStretch(now: now, calendar: calendar) : nil)
    }

    private var sources: Ideas.Sources {
        let today = Habits.dayKey(now, calendar: calendar)
        let habitsToDo = store.habits.filter { habit in
            habit.deletedAt == nil && !store.progress(habit, now: now).isDoneForTheWeek
                && !store.checkedDays(habit).contains(today)
        }
        return Ideas.Sources(
            // Calendar events too, so something already planned there isn't suggested again.
            items: store.items + store.phoneEvents, lists: store.lists, entries: store.entries, habits: store.habits,
            habitsToDo: Set(habitsToDo.map(\.id)),
            friends: friends.friends.compactMap(\.name),
            freeToo: freeToo,
            shared: Set(store.items.map(\.id).filter { store.isShared($0) }))
    }

    /// Only friends who chose to share their free time with me.
    private func loadFreeToo() async {
        guard showsMoods, let stretch else { return }
        var found: [Ideas.FreeToo] = []
        for (friend, busy) in await friends.freeFriends() {
            guard let name = friend.name,
                  let block = FreeTime.overlap(of: busy, with: stretch.start, stretch.end, now: now, calendar: calendar)
            else { continue }
            found.append(Ideas.FreeToo(name: name, block: block))
        }
        freeToo = found
    }

    // MARK: - Actions

    private func another(_ id: String) {
        withAnimation(.snappy) { _ = shown.insert(id) }
        Haptics.light()
    }

    private func add(_ idea: Ideas.Idea) {
        let item = Ideas.apply(idea)
        if case .move = idea.action { store.update(item) } else { store.add(item) }
        Haptics.success()
        finish(idea.text)
    }

    /// The sheet closes; the card says it's on my day.
    private func finish(_ title: String) {
        if style == .sheet {
            dismiss()
        } else {
            withAnimation { addedTitle = title; choice = nil }
        }
    }

    /// Put it on now, for as long as it takes.
    private func doNow(_ pick: PickThree.Pick) {
        let idea = Ideas.Idea(id: "matters-\(pick.item.id)", text: pick.item.title, detail: nil,
                              minutes: pick.minutes, at: Slotting.roundedUp(now, calendar: calendar),
                              action: .move(pick.item))
        store.update(Ideas.apply(idea))
        Haptics.success()
        finish(pick.item.title)
    }
}

/// Chips that wrap onto the next line when they run out of room.
private struct FlowChips: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> (width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (widest, y + rowHeight)
    }
}

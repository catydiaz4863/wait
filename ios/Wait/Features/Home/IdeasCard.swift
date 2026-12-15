import SwiftUI

/// "💡 Free afternoon · 2 – 6 PM": on a light day, a small card with the one thing
/// that matters (if any) and a few ideas for my mood, from my own lists and to-dos.
/// Shows nothing on a busy day or after "Not today". See Logic/Ideas.swift.
struct IdeasCard: View {
    @Environment(ItemStore.self) private var store
    let now: Date
    @AppStorage(Ideas.enabledKey) private var ideasOn = true
    @AppStorage(Ideas.hiddenKey) private var hiddenDay = ""
    @AppStorage(Ideas.offMoodsKey) private var offMoods = ""
    @AppStorage(Ideas.notNowKey) private var saidNotNow = false
    @AppStorage(Ideas.nudgedKey) private var nudged = false
    @AppStorage(Ideas.alwaysKey) private var always = false
    @State private var mood: Ideas.Mood?
    @State private var counts = Ideas.counts()
    @State private var added: Set<String> = []
    @State private var later: Set<String> = []
    @State private var friends = Friends.shared
    /// Friends who share their free time and are free when I am today.
    @State private var freeToo: [Ideas.FreeToo] = []

    private var calendar: Calendar { .current }
    private var todayKey: String { Habits.dayKey(now, calendar: calendar) }

    var body: some View {
        if !ideasOn, Ideas.nudges(ideasOn: ideasOn, saidNotNow: saidNotNow, nudged: nudged), stretch != nil {
            nudge
        } else if ideasOn, hiddenDay != todayKey, let stretch = stretch {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    header(stretch)
                    let one = Ideas.oneThatMatters(store.items, skipping: later, now: now, calendar: calendar)
                    if let one {
                        matters(one, in: stretch)
                    }
                    if !moods.isEmpty {
                        Text("What are you in the mood for?")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                        pills
                    }
                    if let mood, moods.contains(mood) {
                        ideaRows(Ideas.ideas(for: mood, from: sources(featured: one?.id), in: stretch, busy: extraBusy,
                                             now: now, calendar: calendar))
                    }
                }
                .padding(.vertical, 6)
                .listRowBackground(Theme.surface)
                .task(id: stretch.start) { await loadFreeToo(stretch) }
            }
        }
    }

    /// Only friends who chose to share their free time with me.
    private func loadFreeToo(_ stretch: Ideas.Stretch) async {
        var found: [Ideas.FreeToo] = []
        for (friend, busy) in await friends.freeFriends() {
            guard let name = friend.name,
                  let block = FreeTime.overlap(of: busy, with: stretch.start, stretch.end, now: now, calendar: calendar)
            else { continue }
            found.append(Ideas.FreeToo(name: name, block: block))
        }
        freeToo = found
    }

    // MARK: - Pieces

    private var moods: [Ideas.Mood] {
        Ideas.order(counts, getAhead: SetupAnswers.current().areasOn, off: Ideas.offMoods(offMoods))
    }

    /// Said "Not now" in setup: once, on a light day, ask again.
    private var nudge: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Text("👀").font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Lots of free time today. Want ideas for days like this?")
                            .font(.body.weight(.semibold))
                        Text("You picked “Not now” in setup. This shows once.")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                HStack(spacing: 8) {
                    Button {
                        withAnimation { ideasOn = true; nudged = true }
                        Haptics.success()
                    } label: {
                        Text("Turn on")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Theme.primary, in: Capsule())
                            .foregroundStyle(Theme.onPrimary)
                    }
                    Button {
                        withAnimation { nudged = true }
                        Haptics.light()
                    } label: {
                        Text("No thanks")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(Theme.primarySoft, in: Capsule())
                            .foregroundStyle(Theme.primary)
                    }
                }
                .buttonStyle(.borderless)
            }
            .padding(.vertical, 6)
            .listRowBackground(Theme.surface)
        }
    }

    private func header(_ stretch: Ideas.Stretch) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text("💡 \(Ideas.title(stretch, calendar: calendar))")
                .font(.headline)
            Text(stretch.start.formatted(date: .omitted, time: .shortened) + " – "
                 + stretch.end.formatted(date: .omitted, time: .shortened))
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            Spacer()
            Button {
                withAnimation { hiddenDay = todayKey }
                Haptics.light()
            } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Not today")
        }
    }

    /// "⭐ One that matters: Essay · due Friday"  [Do it now] [Later]
    private func matters(_ item: Item, in stretch: Ideas.Stretch) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("⭐ One that matters")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.secondaryText)
                Text(item.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                if let due = item.dueAt {
                    Text("Due " + Ideas.dayName(due, now: now, calendar: calendar))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            HStack(spacing: 8) {
                Button {
                    doNow(item, in: stretch)
                } label: {
                    Text("Do it now")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(Theme.primary, in: Capsule())
                        .foregroundStyle(Theme.onPrimary)
                }
                Button {
                    withAnimation { _ = later.insert(item.id) }
                    Haptics.light()
                } label: {
                    Text("Later")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(Theme.primarySoft, in: Capsule())
                        .foregroundStyle(Theme.primary)
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(12)
        .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
    }

    /// 🥂 Social · 🧹 Chores · 💆 Me time, the one I usually pick first.
    /// One row of three, or two rows of two with Get ahead.
    private var pills: some View {
        let moods = self.moods
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: moods.count > 3 ? 2 : 3),
                         spacing: 8) {
            ForEach(moods) { option in
                let selected = mood == option
                Button {
                    withAnimation(.snappy) { mood = selected ? nil : option }
                    if !selected {
                        Ideas.picked(option)
                        counts = Ideas.counts()
                    }
                    Haptics.light()
                } label: {
                    Text(option.label)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(selected ? Theme.primary : Theme.primarySoft, in: Capsule())
                        .foregroundStyle(selected ? Theme.onPrimary : Theme.primary)
                }
                .buttonStyle(.borderless)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private func ideaRows(_ ideas: [Ideas.Idea]) -> some View {
        if ideas.isEmpty {
            Text(mood == .getAhead
                 ? "Nothing to get ahead on. Add due dates to school or work stuff and it shows up here."
                 : "Nothing here yet. Add places, shows or errands to your lists and ideas show up here.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        }
        ForEach(ideas) { idea in
            let done = added.contains(idea.id)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(idea.text)
                        .font(.body.weight(.medium))
                        .lineLimit(2)
                    Text(([idea.at.formatted(date: .omitted, time: .shortened)] + [idea.detail].compactMap { $0 })
                        .joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    add(idea)
                } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : "plus.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Theme.primary)
                }
                .buttonStyle(.borderless)
                .disabled(done)
                .accessibilityLabel(done ? "Added" : "Add \(idea.text) at \(idea.at.formatted(date: .omitted, time: .shortened))")
            }
        }
    }

    // MARK: - Data

    private var dayRange: (from: Date, to: Date) {
        let from = calendar.startOfDay(for: now)
        return (from, calendar.date(byAdding: .day, value: 1, to: from) ?? now)
    }

    /// Work, school and habit times I asked to see: busy too.
    private var extraBusy: [Item] {
        let range = dayRange
        return store.phoneBusy
            + Schedules.busyItems(store.typedSchedules, from: range.from, to: range.to, calendar: calendar)
            + Habits.busyItems(store.habits, from: range.from, to: range.to, calendar: calendar)
    }

    private var stretch: Ideas.Stretch? {
        Ideas.lightStretch(store.items, busy: extraBusy, hours: store.dayHours(now: now), now: now, calendar: calendar)
            ?? (always ? Ideas.testStretch(now: now, calendar: calendar) : nil)
    }

    private func sources(featured: String?) -> Ideas.Sources {
        let habitsToDo = store.habits.filter { habit in
            habit.deletedAt == nil && !store.progress(habit, now: now).isDoneForTheWeek
                && !store.checkedDays(habit).contains(todayKey)
        }
        return Ideas.Sources(
            // Calendar events too, so something already planned there isn't suggested again.
            items: store.items + store.phoneEvents, lists: store.lists, entries: store.entries, habits: store.habits,
            habitsToDo: Set(habitsToDo.map(\.id)),
            friends: friends.friends.compactMap(\.name),
            freeToo: freeToo,
            shared: Set(store.items.map(\.id).filter { store.isShared($0) }),
            featured: featured)
    }

    // MARK: - Actions

    private func add(_ idea: Ideas.Idea) {
        let item = Ideas.apply(idea)
        if case .move = idea.action { store.update(item) } else { store.add(item) }
        withAnimation { _ = added.insert(idea.id) }
        Haptics.success()
    }

    private func doNow(_ item: Item, in stretch: Ideas.Stretch) {
        let minutes = min(PickThree.estimate(item), stretch.minutes)
        let busy = Slotting.busyTimes(store.items.filter { $0.id != item.id } + extraBusy, calendar: calendar)
        guard let at = Slotting.firstFree(on: stretch.start, window: Ideas.window(of: stretch, calendar: calendar),
                                          minutes: minutes, busy: busy, now: now, calendar: calendar) else { return }
        let idea = Ideas.Idea(id: "matters-\(item.id)", text: item.title, detail: nil, minutes: minutes, at: at,
                              action: .move(item))
        store.update(Ideas.apply(idea))
        Haptics.success()
    }
}

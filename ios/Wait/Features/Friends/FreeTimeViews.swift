import SwiftUI

// Seeing time with friends (mock section 40). Friends see free and busy by default;
// each person picks per friend, or turns it all off. Friends' times show on their page,
// in Calendar's "👥 See with…" (only while picked), in Ideas and in chat.
// See Logic/FreeTime.swift.

// MARK: - Settings

/// Settings › Sharing my time (40.8).
struct FreeTimeSettingsView: View {
    @State private var friends = Friends.shared
    @AppStorage(FreeTime.countsCalendarKey) private var countsCalendar = true
    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { !friends.freeOff }, set: { on in act { try await friends.setFreeOff(!on) } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Friends see when I'm free")
                        Text("Starts as Free and busy for every friend")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                Toggle(isOn: Binding(get: { countsCalendar }, set: { value in
                    countsCalendar = value
                    FreeTimeShare.shared.refresh(force: true)
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Phone calendar counts as busy")
                        Text("Only the times leave your phone, never the names")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            } footer: {
                if let problem { Text(problem).foregroundStyle(Theme.error) }
            }
            Section("Each friend") {
                if friends.friends.isEmpty {
                    Text("Add friends first, with their code.")
                        .foregroundStyle(Theme.secondaryText)
                }
                ForEach(friends.friends) { friend in
                    FriendLevelRow(friend: friend, problem: $problem)
                }
            }
            Section("Never shared") {
                Text("To-dos, lists, habits · names of phone calendar events · where you'll be · who's invited")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Sharing my time")
        .navigationBarTitleDisplayMode(.inline)
        .task { await friends.load() }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        problem = nil
        Task {
            do {
                try await work()
                Haptics.light()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

/// A friend and what they see of me, as a menu: "Angel · Work and school ›".
struct FriendLevelRow: View {
    let friend: Friends.Friend
    @Binding var problem: String?
    var showsFace = true

    var body: some View {
        Menu {
            Picker("What \(friend.displayName) sees", selection: Binding(
                get: { friend.myChosenLevel },
                set: { level in
                    problem = nil
                    Task {
                        do {
                            try await Friends.shared.setLevel(level, with: friend)
                            Haptics.light()
                        } catch {
                            problem = error.localizedDescription
                        }
                    }
                })
            ) {
                ForEach([FreeTime.Level.none, .busy, .work, .all]) { level in
                    Text(level.title).tag(level)
                }
            }
        } label: {
            HStack(spacing: 12) {
                if showsFace { Avatar(name: friend.displayName, id: friend.id) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(showsFace ? friend.displayName : "What \(friend.displayName) sees")
                        .foregroundStyle(Theme.text)
                    if let until = friend.myFreeUntilDate, friend.myLevel > friend.myChosenLevel {
                        Text("\(friend.myLevel.short) until \(until.formatted(date: .omitted, time: .shortened))")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                Spacer()
                Text(friend.myChosenLevel.short + " ›")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

// MARK: - A friend's page

/// Tapping a friend in You: what we share, when we're both free, and their week.
struct FriendView: View {
    let friendId: String

    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    @State private var asking: FreeTime.Block?
    @State private var asked: Set<Date> = []
    @State private var askedMore: Set<String> = []
    @State private var problem: String?
    @State private var removing = false
    /// Kept as it was when I tapped, since blocking takes them off my friends list.
    @State private var blocking: Friends.Friend?
    @State private var reporting: Friends.Friend?
    @State private var now = Date()

    private var friend: Friends.Friend? { friends.friend(friendId) }

    var body: some View {
        Form {
            if let friend {
                header(friend)
                if friend.theirLevel != .none {
                    bothFreeSection(friend)
                }
                Section {
                    FriendLevelRow(friend: friend, problem: $problem, showsFace: false)
                    if friend.theirLevel < .all {
                        askMore(friend)
                    }
                    FriendAskSettings(friend: friend)
                        .padding(.vertical, 4)
                } header: {
                    Text("You and \(friend.displayName)")
                } footer: {
                    if let problem { Text(problem).foregroundStyle(Theme.error) }
                }
                Section {
                    Button("Remove friend", role: .destructive) { removing = true }
                    Button(role: .destructive) {
                        reporting = friend
                    } label: {
                        Label("Report \(friend.displayName)", systemImage: "exclamationmark.bubble")
                    }
                    Button(role: .destructive) {
                        blocking = friend
                    } label: {
                        Label("Block \(friend.displayName)", systemImage: "hand.raised")
                    }
                } footer: {
                    Text("Remove: you're not friends anymore, but you can add each other again. Block: \(friend.displayName) can't reach you at all, and isn't told.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await friends.load()
            if let friend { await friends.loadFree(of: friend, force: true) }
            now = Date()
        }
        .task {
            if let friend { await friends.loadFree(of: friend) }
        }
        .confirmationDialog(askTitle, isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
                            titleVisibility: .visible) {
            Button("Send") { if let block = asking { ask(in: block) } }
        } message: {
            Text("\(friend?.displayName ?? "They") gets a plan to say yes or no to, like any shared plan.")
        }
        .sheet(item: $reporting) { person in
            ReportSheet(person: person) {
                if friends.friend(person.id) == nil { dismiss() }
            }
        }
        .sheet(item: $blocking) { person in
            BlockSheet(person: person) { dismiss() }
        }
        .confirmationDialog("Remove \(friend?.displayName ?? "")?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                guard let friend else { return }
                Task {
                    do {
                        try await friends.remove(friend)
                        dismiss()
                    } catch {
                        problem = error.localizedDescription
                    }
                }
            }
        } message: {
            Text("Things you already share stay shared. You can add each other again with your codes.")
        }
    }

    private var askTitle: String {
        guard let block = asking, let friend else { return "" }
        let plan = FreeTime.hangOut(with: friend.displayName, in: block)
        let span = FreeTime.Block(start: plan.startAt ?? block.start, end: plan.endAt ?? block.end)
        return "Ask \(friend.displayName) to hang out \(FreeTime.day(block.start, now: now, calendar: .current)) · \(FreeTime.range(span, calendar: .current))?"
    }

    private func header(_ friend: Friends.Friend) -> some View {
        Section {
            VStack(spacing: 6) {
                Avatar(name: friend.displayName, id: friend.id, size: 72)
                Text(friend.displayName)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Theme.text)
                if let vibe = friend.vibeText {
                    Text(vibe)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.onPrimarySoft)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Theme.primarySoft, in: Capsule())
                }
                if friend.theirLevel != .none {
                    Text("🗓️ Shares \(friend.theirLevel.short.lowercased()) with you")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        }
    }

    @ViewBuilder
    private func bothFreeSection(_ friend: Friends.Friend) -> some View {
        let theirs = friends.freeTimes[friend.id]?.blocks
        let both = theirs.map { FreeTime.bothFree(mine: FreeTimeShare.shared.myBusy(now: now), theirs: $0, now: now, calendar: .current) } ?? []
        Section {
            if theirs == nil {
                HStack {
                    ProgressView()
                    Text("Looking…").foregroundStyle(Theme.secondaryText)
                }
            } else if both.isEmpty {
                Text("No time you're both free this week.")
                    .foregroundStyle(Theme.secondaryText)
            }
            ForEach(both.prefix(4)) { block in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(FreeTime.emoji(block, calendar: .current)) \(FreeTime.day(block.start, now: now, calendar: .current)) · \(FreeTime.range(block, calendar: .current))")
                            .font(.body.weight(.semibold))
                        Text("You're both free")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    if asked.contains(block.start) {
                        Label("Asked", systemImage: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                    } else {
                        Button("Ask") { asking = block }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Theme.primary, in: Capsule())
                            .foregroundStyle(Theme.onPrimary)
                            .buttonStyle(.borderless)
                    }
                }
            }
            if theirs != nil {
                NavigationLink {
                    FriendWeekView(friendId: friend.id)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(friend.displayName)'s week")
                        Text("Next 7 days · busy and free")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
        } header: {
            Text("When you're both free")
        } footer: {
            Text("Ask sends \(friend.displayName) a plan to say yes or no to.")
        }
    }

    /// "👀 Ask to see more": one level up at a time. Looks the same whatever they answer.
    @ViewBuilder
    private func askMore(_ friend: Friends.Friend) -> some View {
        let next: FreeTime.Level = friend.theirLevel == .none ? .busy : friend.theirLevel == .busy ? .work : .all
        if askedMore.contains(friend.id) {
            Label("Asked \(friend.displayName)", systemImage: "checkmark")
                .foregroundStyle(Theme.secondaryText)
        } else {
            Button {
                act {
                    try await friends.askToSee(next, of: friend)
                    askedMore.insert(friend.id)
                }
            } label: {
                Label(next == .busy ? "Ask to see when they're free"
                      : next == .work ? "Ask to see their work schedule" : "Ask to see their calendar",
                      systemImage: "eye")
            }
        }
    }

    private func ask(in block: FreeTime.Block) {
        guard let friend else { return }
        let plan = FreeTime.hangOut(with: friend.displayName, in: block)
        let store = ItemStore.shared
        store.add(plan)
        Task {
            do {
                try await friends.share(plan, with: [friend.id])
                asked.insert(block.start)
                Haptics.success()
            } catch {
                store.delete(plan)
                problem = error.localizedDescription
            }
        }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        problem = nil
        Task {
            do {
                try await work()
                Haptics.light()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

/// A friend's week: just busy and free. With "Show my week too", the times we're
/// both free light up. Only here, on their page.
struct FriendWeekView: View {
    let friendId: String

    @State private var friends = Friends.shared
    @AppStorage(FreeTime.compareKey) private var compare = false
    @State private var now = Date()

    var body: some View {
        let friend = friends.friend(friendId)
        let name = friend?.displayName ?? "Your friend"
        Form {
            Section {
                Toggle("Show my week too", isOn: $compare)
            }
            Section {
                WeekGrid(theirs: friends.freeTimes[friendId]?.blocks ?? [],
                         mine: compare ? FreeTimeShare.shared.myBusy(now: now) : nil, now: now)
                    .padding(.vertical, 6)
                legend(name)
            } footer: {
                Text("Next 7 days, 8 AM – 10 PM. To see it next to your own day, use 👥 See with… in Calendar.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("\(name)'s week")
        .navigationBarTitleDisplayMode(.inline)
        .task { if let friend { await friends.loadFree(of: friend) } }
    }

    private func legend(_ name: String) -> some View {
        HStack(spacing: 14) {
            swatch(WeekGrid.theirColor, "\(name) busy")
            if compare {
                swatch(WeekGrid.mineColor, "You")
                swatch(WeekGrid.bothColor, "Both free")
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.secondaryText)
    }

    private func swatch(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 12)
            Text(label)
        }
    }
}

/// Seven days side by side, 8 AM – 10 PM: busy filled in. With `mine`, my busy times
/// too and the times we're both free highlighted.
struct WeekGrid: View {
    let theirs: [FreeTime.Block]
    let mine: [FreeTime.Block]?
    let now: Date
    var calendar: Calendar = .current

    static var theirColor: Color { Theme.secondaryText.opacity(0.35) }
    static var mineColor: Color { Theme.primary.opacity(0.35) }
    static var bothColor: Color { Theme.success.opacity(0.3) }

    private let hourHeight: CGFloat = 18
    private var hours: Int { FreeTime.toHour - FreeTime.fromHour }

    var body: some View {
        let days = (0..<FreeTime.days).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now)) }
        let both = mine.map { FreeTime.bothFree(mine: $0, theirs: theirs, now: now, calendar: calendar) } ?? []
        HStack(alignment: .top, spacing: 4) {
            hourLabels
            ForEach(days, id: \.self) { day in
                VStack(spacing: 4) {
                    Text(FreeTime.day(day, now: .distantPast, calendar: calendar).prefix(2))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(calendar.isDate(day, inSameDayAs: now) ? Theme.primary : Theme.secondaryText)
                    column(day, both: both)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary(both: both))
    }

    private var hourLabels: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(" ").font(.caption2.weight(.semibold)).padding(.bottom, 4)
            ZStack(alignment: .topTrailing) {
                Color.clear
                ForEach([8, 12, 16, 20], id: \.self) { hour in
                    Text(hourText(hour))
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.secondaryText)
                        .offset(y: CGFloat(hour - FreeTime.fromHour) * hourHeight - 5)
                }
            }
            .frame(width: 30, height: CGFloat(hours) * hourHeight)
        }
    }

    private func column(_ day: Date, both: [FreeTime.Block]) -> some View {
        let open = calendar.date(bySettingHour: FreeTime.fromHour, minute: 0, second: 0, of: day) ?? day
        let close = open.addingTimeInterval(TimeInterval(hours * 3600))
        func rects(_ blocks: [FreeTime.Block]) -> [(y: CGFloat, height: CGFloat)] {
            blocks.compactMap { block in
                let start = max(block.start, open), end = min(block.end, close)
                guard end > start else { return nil }
                return (CGFloat(start.timeIntervalSince(open) / 3600) * hourHeight,
                        max(CGFloat(end.timeIntervalSince(start) / 3600) * hourHeight, 2))
            }
        }
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 6).fill(Theme.surfaceSecondary)
            ForEach(Array(rects(both).enumerated()), id: \.offset) { _, rect in
                RoundedRectangle(cornerRadius: 4).fill(Self.bothColor)
                    .frame(height: rect.height).offset(y: rect.y)
            }
            ForEach(Array(rects(theirs).enumerated()), id: \.offset) { _, rect in
                RoundedRectangle(cornerRadius: 4).fill(Self.theirColor)
                    .frame(height: rect.height).offset(y: rect.y)
            }
            if let mine {
                ForEach(Array(rects(mine).enumerated()), id: \.offset) { _, rect in
                    RoundedRectangle(cornerRadius: 4).fill(Self.mineColor)
                        .frame(height: rect.height).offset(y: rect.y)
                        .padding(.horizontal, 5)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: CGFloat(hours) * hourHeight, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private func hourText(_ hour: Int) -> String {
        let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: now) ?? now
        return date.formatted(.dateTime.hour())
    }

    private func summary(both: [FreeTime.Block]) -> String {
        let free = mine == nil ? FreeTime.free(busy: theirs, now: now, calendar: calendar) : both
        guard !free.isEmpty else { return "No free time this week." }
        let words = free.prefix(5).map { "\(FreeTime.day($0.start, now: now, calendar: calendar)) \(FreeTime.range($0, calendar: calendar))" }
        return (mine == nil ? "Free: " : "Both free: ") + words.joined(separator: ", ")
    }
}

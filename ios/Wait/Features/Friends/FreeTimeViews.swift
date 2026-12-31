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
            // F5: just for today, without forgetting to take it back.
            if friend.myChosenLevel != .all {
                Button {
                    problem = nil
                    Task {
                        do {
                            try await Friends.shared.shareEverythingForADay(with: friend)
                            Haptics.light()
                        } catch {
                            problem = error.localizedDescription
                        }
                    }
                } label: {
                    Label("Everything for 24 hours", systemImage: "clock")
                }
            }
        } label: {
            HStack(spacing: 12) {
                if showsFace { Avatar(name: friend.displayName, id: friend.id) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(showsFace ? friend.displayName : "What \(friend.displayName) sees")
                        .foregroundStyle(Theme.text)
                    if let until = friend.myFreeUntilDate, friend.myLevel > friend.myChosenLevel {
                        Text("\(friend.myLevel.short) until \(Self.untilText(until))")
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

extension FriendLevelRow {
    /// "4:30 PM" today, "tomorrow 4:30 PM" after that (a 24-hour share).
    static func untilText(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if let next = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: next) {
            return "tomorrow \(time)"
        }
        return "\(date.formatted(.dateTime.weekday(.abbreviated))) \(time)"
    }
}

// MARK: - A friend's page

/// Tapping a friend in You: what we share with each other (47.1). Finding a time with
/// them is in Calendar's See with…, so "Plan with" goes there.
struct FriendView: View {
    let friendId: String

    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    @State private var askedMore: Set<String> = []
    @State private var problem: String?
    @State private var removing = false
    /// Kept as it was when I tapped, since blocking takes them off my friends list.
    @State private var blocking: Friends.Friend?
    @State private var reporting: Friends.Friend?

    private var friend: Friends.Friend? { friends.friend(friendId) }

    var body: some View {
        Form {
            if let friend {
                header(friend)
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
                if friend.theirLevel != .none {
                    Section {
                        Button {
                            AppRouter.shared.seeWithFriend = friend.id
                        } label: {
                            HStack(spacing: 12) {
                                Text("👥").font(.title3)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Plan with \(friend.displayName)")
                                        .font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                                    Text("Opens Calendar with you and \(friend.displayName) side by side")
                                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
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
                    Text("Remove: you're not friends anymore and stop sharing, but you can add each other again. Block: \(friend.displayName) can't reach you at all, and isn't told.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await friends.load() }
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
            Text("What they host leaves your app, and they come off what you host. They aren't told. You can add each other again with your codes.")
        }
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
                if let badges = friend.badgesText {
                    Text(badges)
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

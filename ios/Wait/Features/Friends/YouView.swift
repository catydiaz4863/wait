import SwiftUI
import UIKit

/// You: me and my people. My name and friend code on top, then friend requests, then
/// friends. Settings are behind the gear, top left. Being friends shows nothing; only what I
/// share, one thing at a time.
struct YouView: View {
    private let store = ItemStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    @State private var name = ""
    @State private var editingName = false
    @State private var code = ""
    @State private var addingFriend = false
    @State private var busy = false
    @State private var problem: String?
    @State private var note: String?
    @State private var removing: Friends.Friend?
    @State private var showingPicture = false
    @State private var showsSettings = false
    /// My places, read when the profile opens (they live on this phone only).
    @State private var places = MyPlaces.load()
    /// Off when You is opened from inside Settings.
    private let showsSettingsButton: Bool

    init(showsSettingsButton: Bool = true) {
        self.showsSettingsButton = showsSettingsButton
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
                Form {
                    if !friends.isAvailable {
                        Section {
                            Text("Friends need you signed in.")
                                .foregroundStyle(Theme.secondaryText)
                        }
                    } else {
                        meSection
                        tilesSection(scroller)
                        codeSection
                        circlesSection
                        PlansSection()
                            .id(Spot.plans)
                        placesSection
                        scheduleSection
                        if !friends.requests.isEmpty || !friends.sent.isEmpty {
                            requestsSection
                        }
                        if !friends.friends.isEmpty {
                            Section {
                                ForEach(friends.friends) { friend in
                                    NavigationLink {
                                        FriendView(friendId: friend.id)
                                    } label: {
                                        HStack(spacing: 12) {
                                            Avatar(name: friend.displayName, id: friend.id)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(friend.displayName).font(.body.weight(.semibold))
                                                Text(sharedCount(with: friend))
                                                    .font(.footnote)
                                                    .foregroundStyle(Theme.secondaryText)
                                                if let vibe = friend.vibeText {
                                                    Text(vibe)
                                                        .font(.footnote.weight(.semibold))
                                                        .foregroundStyle(Theme.primary)
                                                }
                                            }
                                        }
                                    }
                                    .padding(.vertical, 4)
                                    .swipeActions {
                                        Button("Remove", role: .destructive) { removing = friend }
                                    }
                                }
                            } header: {
                                Text("Friends")
                            }
                            .id(Spot.friends)
                        }
                        if !friends.friends.isEmpty {
                            Section {
                                NavigationLink {
                                    FreeTimeSettingsView()
                                } label: {
                                    LabeledContent {
                                        Text(friends.freeOff ? "Off" : "On")
                                    } label: {
                                        Text("📅 Sharing my time")
                                    }
                                }
                            } footer: {
                                Text("Friends see when you're free and busy. Pick more or less for each one, or turn it off.")
                            }
                        }
                        if !friends.blocked.isEmpty {
                            Section {
                                NavigationLink {
                                    BlockedView()
                                } label: {
                                    LabeledContent {
                                        Text("\(friends.blocked.count)")
                                    } label: {
                                        Text("🚫 Blocked")
                                    }
                                }
                            }
                        }
                        Section {
                            Label {
                                Text("Friends see nothing but what you share, one thing at a time. No phone numbers or contacts: just the code.")
                            } icon: {
                                Image(systemName: "lock")
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                            .listRowBackground(Color.clear)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Theme.background)
            }
            .navigationBarTitleDisplayMode(.inline)
            // A solid strip behind ⚙️ and Done, so the page never shows through them (39.6).
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .refreshable {
                await friends.load()
                await SharedPlans.shared.load()
            }
            .navigationDestination(isPresented: $showingPicture) {
                PictureView(name: friends.myName ?? "Me")
            }
            .toolbar {
                if showsSettingsButton {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            showsSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                        }
                        .accessibilityLabel("Settings")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showsSettings) {
                SettingsView()
                    .environment(store)
                    .environment(SyncService.shared)
            }
            .task {
                await friends.load()
                name = friends.myName ?? ""
            }
            .onAppear { places = MyPlaces.load() }
            .alert("Add a friend", isPresented: $addingFriend) {
                TextField("Their code, like K7M-4QX", text: $code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button("Send request", action: add)
                Button("Cancel", role: .cancel) { code = "" }
            } message: {
                Text("They get a friend request. You're friends once they accept.")
            }
            .alert("Your name", isPresented: $editingName) {
                TextField("Name", text: $name)
                    .textContentType(.givenName)
                Button("Save", action: saveName)
                Button("Cancel", role: .cancel) { name = friends.myName ?? "" }
            } message: {
                Text("The name friends see.")
            }
            .alert("Hmm", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem ?? "")
            }
            .confirmationDialog(
                "Remove \(removing?.displayName ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                titleVisibility: .visible
            ) {
                Button("Remove", role: .destructive) {
                    guard let friend = removing else { return }
                    Task {
                        do { try await friends.remove(friend) } catch { problem = error.localizedDescription }
                    }
                }
            } message: {
                Text("Things you already share stay shared. You can add each other again with your codes.")
            }
        }
        .environment(store)
        .tint(Theme.primary)
    }

    /// My initial and name, or a first ask for a name.
    @ViewBuilder
    private var meSection: some View {
        Section {
            if let myName = friends.myName {
                VStack(spacing: 6) {
                    Button {
                        showingPicture = true
                    } label: {
                        Avatar(name: myName, id: "me", size: 104)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Theme.text)
                                    .frame(width: 32, height: 32)
                                    .background(Theme.surfaceSecondary, in: Circle())
                                    .overlay(Circle().stroke(Theme.background, lineWidth: 2))
                            }
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Your picture")
                    Button {
                        name = myName
                        editingName = true
                    } label: {
                        HStack(spacing: 6) {
                            Text(myName).font(.title.weight(.heavy))
                                .foregroundStyle(Theme.text)
                            Image(systemName: "pencil").font(.footnote.weight(.bold))
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(myName), change the name friends see")
                    if let myCode = friends.myCode {
                        ShareLink(item: "Add me on wait.: my friend code is \(myCode)") {
                            Text("Code \(myCode) · tap to share")
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    VibeBadge()
                }
                .padding(.top, 4)
                .padding(.bottom, 6)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            } else {
                HStack {
                    TextField("What should friends call you?", text: $name)
                        .textContentType(.givenName)
                        .submitLabel(.done)
                        .onSubmit(saveName)
                    Button("Save", action: saveName)
                        .fontWeight(.semibold)
                        .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    /// Two buttons, the code in small print: there when I need it, not in my face.
    private var codeSection: some View {
        Section {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Button {
                        code = ""
                        addingFriend = true
                    } label: {
                        Label("Add a friend", systemImage: "plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Theme.primary, in: Capsule())
                            .foregroundStyle(Theme.onPrimary)
                    }
                    if let myCode = friends.myCode {
                        ShareLink(item: "Add me on wait.: my friend code is \(myCode)") {
                            Label("Share my code", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Theme.primarySoft, in: Capsule())
                                .foregroundStyle(Theme.onPrimarySoft)
                        }
                    }
                }
                .buttonStyle(.plain)
                if let note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
        }
    }

    /// Where a tile jumps to.
    private enum Spot: Hashable { case friends, circles, plans, places }

    /// Friends · Circles · Plans · Places, with how many (35.1).
    private func tilesSection(_ scroller: ScrollViewProxy) -> some View {
        let plans = SharedPlans.shared.plans.filter { $0.state != .cancelled }.count
        return Section {
            HStack(spacing: 8) {
                tile("👥", friends.friends.count, "Friends") { scroller.scrollTo(Spot.friends, anchor: .top) }
                tile("🔒", store.circles.count, "Circles") { scroller.scrollTo(Spot.circles, anchor: .top) }
                tile("🗳", plans, "Plans") { scroller.scrollTo(Spot.plans, anchor: .top) }
                tile("📍", places.count, "Places") { scroller.scrollTo(Spot.places, anchor: .top) }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        }
    }

    private func tile(_ emoji: String, _ count: Int, _ title: String, _ go: @escaping () -> Void) -> some View {
        Button {
            withAnimation { go() }
        } label: {
            VStack(spacing: 2) {
                Text(emoji).font(.title3)
                Text("\(count)").font(.headline.weight(.heavy)).foregroundStyle(Theme.text)
                Text(title).font(.caption2.weight(.semibold)).foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("\(count) \(title)")
    }

    /// 🔒 My circles: the first few, then all of them (35.1).
    @ViewBuilder
    private var circlesSection: some View {
        if !friends.friends.isEmpty {
            Section {
                ForEach(store.circles.prefix(3)) { circle in
                    let people = CircleText.people(in: circle, friends: friends.friends)
                    NavigationLink {
                        CirclesView()
                    } label: {
                        HStack(spacing: 12) {
                            Text(circle.emoji).font(.title3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(circle.name).font(.body.weight(.semibold))
                                Text(people.isEmpty ? "Nobody yet" : CircleText.join(people.map(\.displayName)))
                                    .font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            FaceStack(people: people.map { (id: $0.id, name: $0.displayName) }, size: 22, limit: 3)
                        }
                    }
                }
                NavigationLink {
                    CirclesView()
                } label: {
                    Text(store.circles.isEmpty ? "🔒 Make a circle" : "See all circles")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.primary)
                }
            } header: {
                Text("🔒 My circles")
            } footer: {
                if store.circles.isEmpty { Text("Groups of friends to invite in one tap. Only you see them.") }
            }
            .id(Spot.circles)
        }
    }

    /// 📍 My places, right from my profile (35.5).
    private var placesSection: some View {
        Section {
            ForEach(places.prefix(3)) { place in
                NavigationLink {
                    MyPlacesPage()
                } label: {
                    HStack(spacing: 12) {
                        Text(place.emoji).font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name).font(.body.weight(.semibold))
                            Text(placeSummary(place)).font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
                        }
                    }
                }
            }
            NavigationLink {
                MyPlacesPage()
            } label: {
                Text(places.isEmpty ? "📍 Add a place" : "See all places")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.primary)
            }
        } header: {
            Text("📍 My places")
        } footer: {
            if places.isEmpty { Text("Log the gym when you’re there, or get your list at the store. Your location stays on your phone.") }
        }
        .id(Spot.places)
    }

    private func placeSummary(_ place: MyPlace) -> String {
        if let habit = store.habits.first(where: { $0.id == place.habitId && $0.deletedAt == nil }) {
            return place.mode == .auto ? "Logs “\(habit.name)” when you’re there" : "Asks to log “\(habit.name)”"
        }
        if let shop = place.store { return "Your list when you’re at \(shop)" }
        return place.place.label
    }

    /// 🗓 My schedule: work or school hours, here with me, not buried in Settings.
    private var scheduleSection: some View {
        Section {
            NavigationLink {
                SchedulesView()
            } label: {
                LabeledContent {
                    Text(store.schedules.isEmpty ? "Add" : "\(store.schedules.count)")
                } label: {
                    Text("🗓 My schedule")
                }
            }
        } footer: {
            Text("Work or school hours. They show on your calendar and Home.")
        }
    }

    private var requestsSection: some View {
        Section("Requests") {
            ForEach(friends.requests) { request in
                HStack(spacing: 12) {
                    Avatar(name: request.displayName, id: request.id)
                    Text(request.displayName).font(.body.weight(.semibold))
                    Spacer()
                    Button("Accept") {
                        act {
                            try await friends.accept(request)
                            AppRouter.shared.freeQuestion = request.id
                        }
                    }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Theme.primary, in: Capsule())
                        .foregroundStyle(Theme.onPrimary)
                    BlockMenu(person: request) {
                        Button("Not now") { act { try await friends.decline(request) } }
                    }
                }
                .buttonStyle(.borderless)
                .disabled(busy)
            }
            ForEach(friends.sent) { asked in
                HStack(spacing: 12) {
                    Avatar(name: asked.displayName, id: asked.id)
                    Text(asked.displayName).font(.body.weight(.semibold))
                    Spacer()
                    Text("Sent · waiting")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
                .swipeActions {
                    Button("Take back", role: .destructive) { act { try await friends.remove(asked) } }
                }
            }
        }
    }

    private func sharedCount(with friend: Friends.Friend) -> String {
        let shared = store.shares.filter { share in
            share.isGoing && share.members.contains { $0.id == friend.id && !$0.hasDeclined }
        }
        let events = shared.filter { $0.kind == .event }.count
        let lists = shared.filter { $0.kind == .list }.count
        var parts: [String] = []
        if events > 0 { parts.append(events == 1 ? "1 shared plan" : "\(events) shared plans") }
        if lists > 0 { parts.append(lists == 1 ? "1 shared list" : "\(lists) shared lists") }
        return parts.isEmpty ? "Nothing shared yet" : parts.joined(separator: " · ")
    }

    private func act(_ work: @escaping () async throws -> Void) {
        busy = true
        Task {
            do {
                try await work()
                Haptics.success()
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }

    private func saveName() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !busy else { return }
        act { try await friends.setName(clean) }
    }

    private func add() {
        let typed = code
        act {
            switch try await friends.add(code: typed) {
            case .requested(let friend):
                note = "Request sent to \(friend.displayName). You're friends once they accept."
            case .friends(let friend):
                note = "\(friend.displayName) and you are friends now."
                AppRouter.shared.freeQuestion = friend.id
            }
        }
    }
}

/// A friend's picture, or their initial in a circle in a color of their own.
struct Avatar: View {
    let name: String
    let id: String
    var size: CGFloat = 34
    /// Shown next to other friends: the color picked so nobody looks alike (40.2).
    var color: UIColor?

    var body: some View {
        if let picture = Pictures.shared.image(for: id) {
            Image(uiImage: picture)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .accessibilityHidden(true)
        } else {
            // Same letter and color as on a friend's notification (FriendFace).
            Text(FriendFace.initial(name))
                .font(.system(size: size * 0.44, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Color(uiColor: color ?? FriendFace.color(for: id)), in: Circle())
                .accessibilityHidden(true)
        }
    }
}

/// Picks friends to invite to one plan or list. Asks for my name first if I have none.
struct FriendPicker: View {
    let title: String
    /// Already going or invited: not offered again.
    let excluded: Set<String>
    let onInvite: ([String]) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    @State private var selected: Set<String> = []
    @State private var name = ""
    @State private var busy = false
    @State private var problem: String?

    private var choices: [Friends.Friend] { friends.friends.filter { !excluded.contains($0.id) } }
    private var needsName: Bool { friends.myName == nil }

    var body: some View {
        NavigationStack {
            List {
                if needsName {
                    Section {
                        TextField("Your name", text: $name)
                            .textContentType(.givenName)
                    } header: {
                        Text("First, the name friends see")
                    }
                }
                if choices.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(friends.friends.isEmpty ? "No friends yet" : "Everyone's already on it")
                                .font(.body.weight(.semibold))
                            Text("Add friends with their code: tap your picture on Home.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        NavigationLink("Add friends") { YouView(showsSettingsButton: false) }
                    }
                } else {
                    if !CircleText.usable(ItemStore.shared.circles, available: choices).isEmpty {
                        Section {
                            CircleChips(selected: $selected, available: choices)
                        }
                    }
                    Section {
                        ForEach(choices) { friend in
                            Button {
                                if selected.contains(friend.id) { selected.remove(friend.id) } else { selected.insert(friend.id) }
                                Haptics.tap()
                            } label: {
                                HStack(spacing: 12) {
                                    Avatar(name: friend.displayName, id: friend.id)
                                    Text(friend.displayName).foregroundStyle(Theme.text)
                                    Spacer()
                                    Image(systemName: selected.contains(friend.id) ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(selected.contains(friend.id) ? Theme.primary : Theme.secondaryText)
                                }
                            }
                        }
                    } footer: {
                        Text("They'll see only this. It shows up on their calendar once they say they're going.")
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Inviting…" : "Invite", action: invite)
                        .fontWeight(.semibold)
                        .disabled(busy || selected.isEmpty || (needsName && name.trimmingCharacters(in: .whitespaces).isEmpty))
                }
            }
            .task { if friends.friends.isEmpty || friends.myCode == nil { await friends.load() } }
            .alert("Hmm", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(problem ?? "")
            }
        }
        .tint(Theme.primary)
    }

    private func invite() {
        busy = true
        Task {
            do {
                if needsName { try await friends.setName(name) }
                try await onInvite(Array(selected))
                Haptics.success()
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }
}

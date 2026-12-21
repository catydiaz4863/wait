import SwiftUI

// MARK: - 35.2 My circles

/// My own groups of friends. Only I see them.
struct CirclesView: View {
    private let store = ItemStore.shared
    @State private var friends = Friends.shared
    @State private var editing: FriendCircle?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if !store.circles.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(store.circles.enumerated()), id: \.element.id) { index, circle in
                            if index > 0 { Divider().padding(.leading, 52) }
                            Button { editing = circle } label: { row(circle) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }

                Button {
                    editing = FriendCircle(name: "", emoji: FriendCircle.emojis[0])
                } label: {
                    Text("🔒 New circle").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Only you see your circles").font(.body.weight(.bold))
                    Text("Nobody knows which circles they’re in, or that circles exist. Your friends have their own circles, and they’re just as private.")
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                Text("Circles only hold friends. Removing a friend takes them out of every circle.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
            .padding(16)
        }
        .background(Theme.background)
        .navigationTitle("My circles")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = FriendCircle(name: "", emoji: FriendCircle.emojis[0])
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New circle")
            }
        }
        .sheet(item: $editing) { circle in
            CircleEditorView(circle: circle, isNew: !store.circles.contains { $0.id == circle.id })
        }
    }

    private func row(_ circle: FriendCircle) -> some View {
        let people = CircleText.people(in: circle, friends: friends.friends)
        return HStack(spacing: 12) {
            Text(circle.emoji).font(.system(size: 26)).frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(circle.name).font(.body.weight(.bold)).foregroundStyle(Theme.text)
                Text(people.count == 1 ? "1 person" : "\(people.count) people")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 8)
            FaceStack(people: people.map { (id: $0.id, name: $0.displayName) }, size: 24, limit: 5)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 35.3 Make or change a circle

struct CircleEditorView: View {
    @State var circle: FriendCircle
    let isNew: Bool

    private let store = ItemStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    @State private var confirmingDelete = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Text(circle.emoji).font(.system(size: 30))
                        TextField("Name it, like Girls", text: $circle.name)
                            .font(.system(size: 22, weight: .heavy))
                            .submitLabel(.done)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    FlowLayout(spacing: 6) {
                        ForEach(FriendCircle.emojis, id: \.self) { emoji in
                            Button {
                                circle.emoji = emoji
                                Haptics.tap()
                            } label: {
                                Text(emoji)
                                    .font(.system(size: 18))
                                    .frame(width: 44, height: 36)
                                    .background(circle.emoji == emoji ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(circle.emoji == emoji ? .isSelected : [])
                        }
                    }

                    PlanCard(title: nil) {
                        let ids = Set(circle.members)
                        Text("WHO’S IN · \(friends.friends.filter { ids.contains($0.id) }.count)")
                            .font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
                        if friends.friends.isEmpty {
                            Text("No friends yet. Add them with their code in You.")
                                .font(.subheadline).foregroundStyle(Theme.secondaryText)
                        } else {
                            FlowLayout(spacing: 4) {
                                ForEach(friends.friends) { friend in
                                    FriendToggle(friend: friend, on: ids.contains(friend.id)) {
                                        if ids.contains(friend.id) {
                                            circle.members.removeAll { $0 == friend.id }
                                        } else {
                                            circle.members.append(friend.id)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Text("Only you see this. Nobody gets a notification when you add or remove them.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.horizontal, 4)

                    if !isNew {
                        Button("Delete circle", role: .destructive) { confirmingDelete = true }
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.error)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 6)
                            .confirmationDialog("Delete \(circle.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                                Button("Delete circle", role: .destructive) {
                                    store.deleteCircle(circle)
                                    dismiss()
                                }
                            } message: {
                                Text("Your friends stay your friends. Nobody is told.")
                            }
                    }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle(isNew ? "New circle" : circle.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.save(circle)
                        // Lists shared with this circle reach anyone new in it (48.4).
                        let saved = circle
                        Task { await Friends.shared.inviteNewMembers(of: saved) }
                        Haptics.success()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(circle.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .task { if friends.friends.isEmpty { await friends.load() } }
        }
        .tint(Theme.primary)
    }
}

/// A friend's face that turns on and off: a ring and a check when on (35.3, 35.4).
struct FriendToggle: View {
    let friend: Friends.Friend
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button {
            action()
            Haptics.tap()
        } label: {
            VStack(spacing: 3) {
                Avatar(name: friend.displayName, id: friend.id, size: 46)
                    .overlay(Circle().stroke(on ? Theme.primary : .clear, lineWidth: 3).padding(-3))
                    .overlay(alignment: .bottomTrailing) {
                        if on {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.primary)
                                .background(Circle().fill(Theme.surface))
                                .offset(x: 2, y: 2)
                        }
                    }
                Text(friend.displayName).font(.caption).foregroundStyle(Theme.text).lineLimit(1)
            }
            .frame(width: 62)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(friend.displayName)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - 35.4 Inviting with a circle

/// The circle chips above the friends when inviting: tap one to pick everyone in it,
/// then untap anyone just for this time. The circle itself never changes here.
struct CircleChips: View {
    @Binding var selected: Set<String>
    /// Friends who can be invited (already going or invited left out).
    let available: [Friends.Friend]

    private let store = ItemStore.shared
    /// Circles I tapped on.
    @State private var tapped: Set<String> = []

    var body: some View {
        let shown = CircleText.usable(store.circles, available: available)
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("CIRCLES").font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
                FlowLayout(spacing: 6) {
                    ForEach(shown, id: \.circle.id) { entry in
                        let on = isOn(entry)
                        PlanChip(text: CircleText.chip(entry.circle, members: entry.members.count,
                                                       picked: entry.members.filter(selected.contains).count, on: on),
                                 selected: on) {
                            toggle(entry, on: on)
                            Haptics.tap()
                        }
                    }
                }
            }
        }
    }

    /// Lit up while I tapped it and someone in it is still picked, or everyone in it is.
    private func isOn(_ entry: CircleText.Usable) -> Bool {
        let picked = entry.members.filter(selected.contains).count
        return picked == entry.members.count || (tapped.contains(entry.circle.id) && picked > 0)
    }

    private func toggle(_ entry: CircleText.Usable, on: Bool) {
        if on {
            tapped.remove(entry.circle.id)
            selected.subtract(entry.members)
        } else {
            tapped.insert(entry.circle.id)
            selected.formUnion(entry.members)
        }
    }

    /// "Leo is left out of this one plan. Your Girls circle stays the same." Nil when nobody is.
    static func leftOut(selected: Set<String>, available: [Friends.Friend], circles: [FriendCircle]) -> String? {
        for entry in CircleText.usable(circles, available: available) {
            let picked = entry.members.filter(selected.contains)
            guard !picked.isEmpty, picked.count < entry.members.count else { continue }
            let out = entry.members.filter { !selected.contains($0) }
            let names = out.compactMap { id in available.first { $0.id == id }?.displayName }
            guard !names.isEmpty else { continue }
            let who = CircleText.join(names)
            return "\(who) \(names.count == 1 ? "is" : "are") left out of this one. Your \(entry.circle.name) circle stays the same."
        }
        return nil
    }
}

/// Words and picks for circles, kept apart so tests can check them.
enum CircleText {
    struct Usable {
        let circle: FriendCircle
        /// Members who are still friends and can be invited.
        let members: [String]
    }

    /// Circles with at least one friend who can be invited.
    static func usable(_ circles: [FriendCircle], available: [Friends.Friend]) -> [Usable] {
        let ids = Set(available.map(\.id))
        return circles.compactMap { circle in
            let members = circle.friendIds(among: ids)
            return members.isEmpty ? nil : Usable(circle: circle, members: members)
        }
    }

    /// Members who are still my friends.
    static func people(in circle: FriendCircle, friends: [Friends.Friend]) -> [Friends.Friend] {
        circle.members.compactMap { id in friends.first { $0.id == id } }
    }

    /// "🏀 The crew · 4 of 5" when I untapped someone, else "🏀 The crew".
    static func chip(_ circle: FriendCircle, members: Int, picked: Int, on: Bool) -> String {
        let base = "\(circle.emoji) \(circle.name)"
        return on && picked < members ? "\(base) · \(picked) of \(members)" : base
    }

    /// "Leo", "Leo and Sam", "Leo, Sam and Eli".
    static func join(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        default: return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        }
    }
}

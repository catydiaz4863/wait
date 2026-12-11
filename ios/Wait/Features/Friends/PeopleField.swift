import SwiftUI

/// The editor's People: names as chips. Typing "An" offers Angel from my friends; picking
/// her invites her when I save. Anyone else ("Sam") is just a name on my plan.
struct PeopleField: View {
    /// Plain names, kept on my plan only.
    @Binding var names: [String]
    /// Friends I picked: invited on save.
    @Binding var invitees: [Friends.Friend]
    /// Who's already on it (shared plans).
    let members: [Share.Member]
    /// Friends can be invited: a dated plan that doesn't repeat.
    let canInvite: Bool

    @State private var friends = Friends.shared
    @State private var typed = ""
    @FocusState private var focused: Bool

    private var trimmed: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Friends who fit what I typed. While the field is empty and I'm in it, my friends
    /// (a few), so I don't have to remember how a name is spelled.
    private var suggestions: [Friends.Friend] {
        guard friends.isAvailable else { return [] }
        let taken = Set(invitees.map(\.id) + members.map(\.id))
        let found = trimmed.isEmpty ? (focused ? friends.friends : []) : friends.matching(trimmed)
        return Array(found.filter { !taken.contains($0.id) }.prefix(4))
    }

    /// Names that aren't a friend already on it (the chat may have added "Angel" as a
    /// name before he was invited).
    private var plainNames: [String] {
        let onIt = Set((members.map(\.displayName) + invitees.map(\.displayName))
            .map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) })
        return names.filter { name in
            let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            return !onIt.contains(folded) && !onIt.contains { $0.split(separator: " ").first.map(String.init) == folded }
        }
    }

    var body: some View {
        if !members.isEmpty || !invitees.isEmpty || !plainNames.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(members) { member in
                    chip(member.displayName, id: member.id, note: member.isInvited ? "invited" : nil, remove: nil)
                }
                ForEach(invitees) { friend in
                    chip(friend.displayName, id: friend.id, note: "invite on save") {
                        invitees.removeAll { $0.id == friend.id }
                    }
                }
                ForEach(plainNames, id: \.self) { name in
                    chip(name, id: nil, note: nil) { names.removeAll { $0 == name } }
                }
            }
            .padding(.vertical, 4)
        }
        TextField(friends.isAvailable && !friends.friends.isEmpty ? "Add a name or a friend" : "Add a name",
                  text: $typed)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($focused)
            .onSubmit(addName)
            // Friends may not be loaded yet if You was never opened since launch.
            .task { if friends.isAvailable && friends.friends.isEmpty { await friends.load() } }
        ForEach(suggestions) { friend in
            Button {
                Haptics.tap()
                invitees.append(friend)
                typed = ""
            } label: {
                HStack(spacing: 10) {
                    Avatar(name: friend.displayName, id: friend.id, size: 28)
                    Text(friend.displayName).foregroundStyle(Theme.text)
                    Spacer()
                    Text(canInvite ? "Friend · invite" : "Give it a day to invite")
                        .font(.footnote)
                        .foregroundStyle(canInvite ? Theme.primary : Theme.secondaryText)
                }
            }
            .disabled(!canInvite)
        }
        if !trimmed.isEmpty {
            Button(action: addName) {
                Label("Add “\(trimmed)” as just a name", systemImage: "plus")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func addName() {
        let name = trimmed
        typed = ""
        guard !name.isEmpty, !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        names.append(name)
    }

    private func chip(_ name: String, id: String?, note: String?, remove: (() -> Void)?) -> some View {
        HStack(spacing: 6) {
            if let id {
                Avatar(name: name, id: id, size: 20)
            } else {
                Image(systemName: "person")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Text(name)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.text)
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            if let remove {
                Button(action: remove) {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.secondaryText)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove \(name)")
            }
        }
        .padding(.leading, id == nil ? 10 : 4)
        .padding(.trailing, 10)
        .padding(.vertical, 4)
        .background(Theme.surfaceSecondary, in: Capsule())
    }
}

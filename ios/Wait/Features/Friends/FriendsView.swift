import SwiftUI
import UIKit

/// Friends, from You: my code to share, a box for theirs, and who I've added.
/// Being friends shows nothing; only what I share, one thing at a time.
struct FriendsView: View {
    private let store = ItemStore.shared
    @State private var friends = Friends.shared
    @State private var name = ""
    @State private var code = ""
    @State private var busy = false
    @State private var problem: String?
    @State private var added: String?
    @State private var removing: Friends.Friend?

    var body: some View {
        Form {
            if !friends.isAvailable {
                Section {
                    Text("Friends need you signed in, with test mode off.")
                        .foregroundStyle(Theme.secondaryText)
                }
            } else {
                codeSection
                nameSection
                addSection
                if !friends.friends.isEmpty {
                    Section("Your friends") {
                        ForEach(friends.friends) { friend in
                            HStack(spacing: 12) {
                                Avatar(name: friend.displayName, id: friend.id)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(friend.displayName).font(.body.weight(.semibold))
                                    Text(sharedCount(with: friend))
                                        .font(.footnote)
                                        .foregroundStyle(Theme.secondaryText)
                                }
                            }
                            .swipeActions {
                                Button("Remove", role: .destructive) { removing = friend }
                            }
                        }
                    }
                }
                Section {
                    Label {
                        Text("**Friends see nothing by default.** Not your calendar, lists or habits. Only the plans and lists you share, one at a time.")
                    } icon: {
                        Image(systemName: "lock.fill").foregroundStyle(Theme.primary)
                    }
                    .font(.subheadline)
                } footer: {
                    Text("No phone numbers or contacts. Just the code.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Friends")
        .task {
            await friends.load()
            name = friends.myName ?? ""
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

    private var codeSection: some View {
        Section {
            VStack(spacing: 12) {
                Text("Your friend code")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                Text(friends.myCode ?? "…")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .tracking(4)
                    .foregroundStyle(Theme.primary)
                    .textSelection(.enabled)
                if let myCode = friends.myCode {
                    HStack(spacing: 10) {
                        ShareLink(item: "Add me on wait.: my friend code is \(myCode)") {
                            Label("Share code", systemImage: "square.and.arrow.up")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Theme.primary, in: Capsule())
                                .foregroundStyle(Theme.onPrimary)
                        }
                        Button {
                            UIPasteboard.general.string = myCode
                            Haptics.success()
                        } label: {
                            Text("Copy")
                                .font(.body.weight(.semibold))
                                .padding(.horizontal, 22)
                                .padding(.vertical, 11)
                                .background(Theme.primarySoft, in: Capsule())
                                .foregroundStyle(Theme.onPrimarySoft)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }

    private var nameSection: some View {
        Section {
            HStack {
                TextField("Your name", text: $name)
                    .textContentType(.givenName)
                    .submitLabel(.done)
                    .onSubmit(saveName)
                if name.trimmingCharacters(in: .whitespaces) != (friends.myName ?? "") && !name.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button("Save", action: saveName)
                        .fontWeight(.semibold)
                        .disabled(busy)
                }
            }
        } header: {
            Text("The name friends see")
        }
    }

    private var addSection: some View {
        Section {
            HStack {
                TextField("Their code, like K7M-4QX", text: $code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                    .submitLabel(.go)
                    .onSubmit(add)
                Button("Add", action: add)
                    .fontWeight(.semibold)
                    .disabled(busy || code.filter { $0.isLetter || $0.isNumber }.count < 6)
            }
        } header: {
            Text("Add a friend")
        } footer: {
            if let added {
                Text("\(added) and you are friends now.")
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

    private func saveName() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !busy else { return }
        busy = true
        Task {
            do { try await friends.setName(clean) } catch { problem = error.localizedDescription }
            busy = false
        }
    }

    private func add() {
        guard !busy else { return }
        busy = true
        Task {
            do {
                let friend = try await friends.add(code: code)
                added = friend.displayName
                code = ""
                Haptics.success()
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }
}

/// A friend's initial in a circle, in a color of their own.
struct Avatar: View {
    let name: String
    let id: String
    var size: CGFloat = 34

    private static let colors: [Color] = [
        Color(red: 0.79, green: 0.64, blue: 0.15), Color(red: 0.62, green: 0.37, blue: 0.42),
        Color(red: 0.31, green: 0.53, blue: 0.45), Color(red: 0.36, green: 0.45, blue: 0.70),
        Color(red: 0.72, green: 0.45, blue: 0.27), Color(red: 0.52, green: 0.40, blue: 0.66),
    ]

    var body: some View {
        let index = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % Self.colors.count
        Text(String(name.first ?? "?").uppercased())
            .font(.system(size: size * 0.44, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Self.colors[index], in: Circle())
            .accessibilityHidden(true)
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
                            Text("Add friends with their code in You → Friends.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        NavigationLink("Friends") { FriendsView() }
                    }
                } else {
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

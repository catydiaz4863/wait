import SwiftUI

// Blocking someone: they can't reach me at all, and aren't told. Reached from a friend's
// page, or the ⋯ on any request, invite or to-do someone sends me (no need to be friends
// first). Unblocking lives in You → Blocked. See backend/src/block.ts.

/// "Block Jenny?": what happens, in plain words, before I tap.
struct BlockSheet: View {
    let person: Friends.Friend
    var onBlocked: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        let name = person.displayName
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 8) {
                    Avatar(name: name, id: person.id, size: 56)
                    Text("Block \(name)?")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Theme.text)
                }
                VStack(alignment: .leading, spacing: 14) {
                    point("👋", "You're not friends anymore", "\(name) leaves your friends list.")
                    point("🚫", "\(name) can't reach you", "No requests, plans, lists, nudges or to-dos. Your code won't work for \(name).")
                    point("🙈", "\(name) stops seeing you", "No free time, no picture.")
                    point("🧹", "Shared plans and lists", "Ones just you and \(name) share go away. Group ones stay, without \(name)'s nudges.")
                    point("🤫", "\(name) isn't told", "To \(name), it looks like your code doesn't exist.")
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))

                if let problem {
                    Text(problem).font(.footnote).foregroundStyle(Theme.error)
                }
                Button(action: block) {
                    Group {
                        if busy { ProgressView().tint(.white) } else { Text("Block \(name)") }
                    }
                    .font(.body.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Theme.error, in: Capsule())
                    .foregroundStyle(.white)
                }
                .disabled(busy)
                Button("Cancel") { dismiss() }
                    .font(.body)
                    .foregroundStyle(Theme.secondaryText)
                Text("You can unblock any time in You → Blocked.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(20)
        }
        .background(Theme.background)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func point(_ emoji: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(emoji).font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text(detail).font(.footnote).foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func block() {
        busy = true
        problem = nil
        Task {
            do {
                try await friends.block(person)
                Haptics.success()
                dismiss()
                onBlocked()
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }
}

/// The ⋯ next to something someone sent me: whatever else fits there, then Block.
struct BlockMenu<Extra: View>: View {
    let person: Friends.Friend
    @ViewBuilder var extra: () -> Extra

    @State private var blocking = false

    var body: some View {
        Menu {
            extra()
            Button(role: .destructive) {
                blocking = true
            } label: {
                Label("Block \(person.displayName)", systemImage: "hand.raised")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.footnote.weight(.bold))
                .frame(width: 40, height: 40)
                .background(Theme.primarySoft, in: Circle())
                .foregroundStyle(Theme.onPrimarySoft)
                .contentShape(Circle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("More")
        .sheet(isPresented: $blocking) {
            BlockSheet(person: person)
        }
    }
}

extension BlockMenu where Extra == EmptyView {
    init(person: Friends.Friend) {
        self.init(person: person) { EmptyView() }
    }
}

/// You → Blocked: who, and Unblock. Only shown once I've blocked someone.
struct BlockedView: View {
    @State private var friends = Friends.shared
    @State private var problem: String?

    var body: some View {
        Form {
            Section {
                if friends.blocked.isEmpty {
                    Text("No one. 🌿").foregroundStyle(Theme.secondaryText)
                }
                ForEach(friends.blocked) { person in
                    HStack(spacing: 12) {
                        Avatar(name: person.displayName, id: person.id)
                        Text(person.displayName).font(.body.weight(.semibold))
                        Spacer()
                        Button("Unblock") {
                            Task {
                                do {
                                    try await friends.unblock(person)
                                    Haptics.light()
                                } catch {
                                    problem = error.localizedDescription
                                }
                            }
                        }
                        .fontWeight(.semibold)
                        .buttonStyle(.borderless)
                    }
                }
            } footer: {
                Text(problem ?? "Unblocking doesn't make you friends again. You'd add each other with your codes.")
                    .foregroundStyle(problem == nil ? Theme.secondaryText : Theme.error)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Blocked")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await friends.load() }
    }
}

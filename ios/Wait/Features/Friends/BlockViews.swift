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
                    point("🧹", "What \(name) hosts goes away", "Plans, lists, occasions and challenges \(name) made leave your app.")
                    point("👥", "What you host stays", "\(name) comes off it. Everyone else stays.")
                    point("🙅", "A friend's group plans", "You both stay on them, but you won't see each other there.")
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
    @State private var reporting = false

    var body: some View {
        Menu {
            extra()
            Button(role: .destructive) {
                reporting = true
            } label: {
                Label("Report \(person.displayName)", systemImage: "exclamationmark.bubble")
            }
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
        .sheet(isPresented: $reporting) {
            ReportSheet(person: person)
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
                Text(problem ?? "Unblocking doesn't make you friends again or bring back what you shared. You'd add each other with your codes.")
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

/// "Report Jenny": why, an optional note, and block them too (on by default). Goes to
/// us so we can look within a few days; they aren't told.
struct ReportSheet: View {
    let person: Friends.Friend
    var onDone: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    @State private var reason: Friends.ReportReason?
    @State private var note = ""
    @State private var alsoBlock = true
    @State private var busy = false
    @State private var problem: String?
    @State private var sent = false

    var body: some View {
        let name = person.displayName
        NavigationStack {
            Form {
                if sent {
                    Section {
                        VStack(spacing: 10) {
                            Text("🙏").font(.system(size: 44))
                            Text("Thanks for telling us").font(.title3.weight(.bold))
                            Text("We'll look at it within a few days. \(name) isn't told.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                    }
                } else {
                    Section("What's going on?") {
                        ForEach(Friends.ReportReason.allCases) { option in
                            Button {
                                reason = option
                            } label: {
                                HStack {
                                    Text(option.title).foregroundStyle(Theme.text)
                                    Spacer()
                                    if reason == option {
                                        Image(systemName: "checkmark").foregroundStyle(Theme.primary).fontWeight(.semibold)
                                    }
                                }
                            }
                        }
                    }
                    Section {
                        TextField("Anything else we should know? (optional)", text: $note, axis: .vertical)
                            .lineLimit(2...5)
                    }
                    Section {
                        Toggle("Also block \(name)", isOn: $alsoBlock)
                    } footer: {
                        Text("Block: \(name) can't reach you at all. Neither one tells \(name).")
                    }
                    if let problem {
                        Text(problem).foregroundStyle(Theme.error)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(sent ? "" : "Report \(name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if sent {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss(); onDone() }
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(action: send) {
                            if busy { ProgressView() } else { Text("Send").fontWeight(.semibold) }
                        }
                        .disabled(reason == nil || busy)
                    }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func send() {
        guard let reason else { return }
        busy = true
        problem = nil
        Task {
            do {
                try await friends.report(person, reason: reason, note: note)
                if alsoBlock { try await friends.block(person) }
                Haptics.success()
                sent = true
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }
}

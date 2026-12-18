import SwiftUI

/// On Home (32.6): what I asked friends to do, until it's done, a no, or dropped.
/// "Waiting for an answer" until they accept; then "Planned · not done yet", theirs to plan.
/// A 👋 on each, 3 in all per ask. No check-ins for me to keep up with: I just hear.
struct WaitingOnFriendsSections: View {
    /// The one I tapped: Home shows its page (FriendAskPage).
    @Binding var open: FriendAsk?
    @State private var friends = Friends.shared

    var body: some View {
        let asked = friends.asksFromMe.filter { $0.state == .asked }
        let planned = friends.asksFromMe.filter { $0.state == .added }
        Group {
            if !asked.isEmpty {
                Section {
                    ForEach(asked) { ask in row(ask) }
                } header: {
                    SectionTitle("⏳ Waiting for an answer · \(asked.count)")
                }
            }
            if !planned.isEmpty {
                Section {
                    ForEach(planned) { ask in row(ask) }
                } header: {
                    SectionTitle("📅 Planned · not done yet · \(planned.count)")
                }
            }
        }
    }

    private func row(_ ask: FriendAsk) -> some View {
        Button { open = ask } label: {
            HStack(spacing: 12) {
                Avatar(name: ask.name, id: ask.person, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(ask.name) · \(ask.title)")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                    Text(FriendAskPage.status(ask))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 8)
                if ask.nudgesLeft > 0 {
                    Text("👋 Nudge")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .overlay(Capsule().strokeBorder(Theme.inputBorder))
                        .foregroundStyle(Theme.text)
                } else {
                    Text("No nudges left")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Nudge or drop it")
    }
}

/// Tap one (32.7): 👋 Nudge (you see exactly what they get) or Drop it. Nothing else.
struct FriendAskPage: View {
    let askId: String

    @Environment(\.dismiss) private var dismiss
    @State private var friends = Friends.shared
    @State private var just = false
    @State private var busy = false
    @State private var sent = false
    @State private var problem: String?
    @State private var asksDrop = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let ask = friends.asksFromMe.first(where: { $0.id == askId }) {
                    content(ask)
                        .padding(20)
                }
            }
            .background(Theme.background)
            .navigationTitle("Waiting on")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.primary)
    }

    @ViewBuilder
    private func content(_ ask: FriendAsk) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Avatar(name: ask.name, id: ask.person, size: 64)
                Text(ask.title)
                    .font(.title2.weight(.bold))
                    .multilineTextAlignment(.center)
                Text("You asked \(ask.name)\(Self.askedOn(ask).map { " · \($0)" } ?? "") · \(Self.short(ask))")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
            }

            if ask.isOpen {
                nudgeCard(ask)

                Button(role: .destructive) { asksDrop = true } label: {
                    Text("Drop it")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .overlay(Capsule().strokeBorder(Theme.inputBorder))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.error)
                .disabled(busy)
                .confirmationDialog("Drop it for you and \(ask.name)?", isPresented: $asksDrop, titleVisibility: .visible) {
                    Button("Drop it", role: .destructive) { drop(ask) }
                }

                Text("Drop it removes it for you and \(ask.name).")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            } else {
                Text(ask.stateText)
                    .foregroundStyle(Theme.secondaryText)
            }

            if let problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(Theme.error)
                    .multilineTextAlignment(.center)
            }
        }
    }

    @ViewBuilder
    private func nudgeCard(_ ask: FriendAsk) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("👋 NUDGE \(ask.name.uppercased())")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.warning)
            if ask.nudgesLeft == 0 {
                Text("You've nudged \(ask.name) 3 times. That's all for this one, so it doesn't feel like pestering.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            } else if sent {
                Text("👋 Sent. \(ask.nudgesLeft) left.")
                    .font(.subheadline.weight(.semibold))
            } else {
                Text("\(ask.name) gets this, nothing else:")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                VStack(alignment: .leading, spacing: 2) {
                    Text("👋 \(friends.myName ?? "You")").font(.subheadline.weight(.bold))
                    Text(ask.nudgeText(just: just)).font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 14))
                HStack(spacing: 8) {
                    choice("About this", on: !just) { just = false }
                    choice("Just a 👋", on: just) { just = true }
                }
                Button { nudge(ask) } label: {
                    Text("Send nudge · \(ask.nudgesLeft) left")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Theme.primary, in: Capsule())
                        .foregroundStyle(Theme.onPrimary)
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.inputBorder))
    }

    private func choice(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(on ? Theme.primary : Color.clear, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.inputBorder))
                .foregroundStyle(on ? Theme.onPrimary : Theme.text)
        }
        .buttonStyle(.plain)
    }

    private func nudge(_ ask: FriendAsk) {
        busy = true
        problem = nil
        Task {
            do {
                try await friends.nudgeAsk(ask, just: just)
                sent = true
                Haptics.light()
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }

    private func drop(_ ask: FriendAsk) {
        busy = true
        problem = nil
        Task {
            do {
                try await friends.dropAsk(ask)
                Haptics.light()
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }

    /// "Not accepted yet · asked Dec 15", "Accepted · for Sat 10:00 AM", "Accepted · nudged 3 times".
    static func status(_ ask: FriendAsk, now: Date = Date()) -> String {
        if ask.state == .asked {
            return ["Not accepted yet", askedOn(ask).map { "asked \($0)" }].compactMap { $0 }.joined(separator: " · ")
        }
        if ask.nudgesLeft == 0 { return "Accepted · nudged 3 times" }
        return "Accepted · " + (ask.whenText(now: now).map { "for \($0)" } ?? "no time set")
    }

    private static func short(_ ask: FriendAsk) -> String {
        ask.state == .asked ? "not accepted yet" : "accepted"
    }

    /// "Dec 15", when I asked.
    static func askedOn(_ ask: FriendAsk) -> String? {
        ask.createdAt.flatMap(FriendAsk.parseDate).map { $0.formatted(.dateTime.month(.abbreviated).day()) }
    }
}

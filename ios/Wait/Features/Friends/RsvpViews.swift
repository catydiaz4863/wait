import SwiftUI

// MARK: - 36.2 Are you going?

/// Yes · Maybe · Can't go for a friend's event or an occasion, everyone's answers, and
/// "Remove from my calendar". Changed anytime: the host doesn't have to invite me again.
struct RsvpCard: View {
    let source: AnswerNeeded.Source
    /// Called once it's off my calendar ("Remove from my calendar").
    var onRemoved: (() -> Void)?

    @Environment(ItemStore.self) private var store
    @State private var plans = SharedPlans.shared
    @State private var busy = false
    @State private var problem: String?
    @State private var askingCantGo = false

    private var share: Share? {
        if case .share(let id) = source { return store.share(for: id) }
        return nil
    }

    private var plan: SharedPlan? {
        if case .plan(let id) = source { return plans.plan(id) }
        return nil
    }

    private var title: String { share?.event?.title ?? plan?.fullTitle ?? "it" }

    private var hostName: String {
        if let plan { return plan.host.name }
        guard let share else { return "The host" }
        return share.members.first { $0.id == share.createdBy }?.displayName ?? share.inviter?.displayName ?? "The host"
    }

    /// My answer so far (nil: none yet).
    private var mine: SharedPlan.Rsvp? {
        if let plan { return plan.me.rsvp }
        switch share?.myStatus {
        case "going": return .yes
        case "maybe": return .maybe
        case "declined": return .no
        default: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Are you going?").font(.body.weight(.bold))
                HStack(spacing: 6) {
                    answerButton(.yes, "✅ Yes")
                    answerButton(.maybe, "🤔 Maybe")
                    cantGoButton
                }
                Text("Change it anytime, even last minute. \(hostName) doesn’t have to invite you again.")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
                if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.error) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            let people = everyone
            if !people.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("EVERYONE · \(people.count)")
                        .font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
                        .padding(.bottom, 4)
                    ForEach(people, id: \.id) { person in
                        HStack(spacing: 10) {
                            Avatar(name: person.name, id: person.id, size: 30)
                            Text(person.name).font(.subheadline.weight(.bold)).foregroundStyle(Theme.text)
                            Spacer()
                            Text(person.said).font(.footnote).foregroundStyle(Theme.secondaryText)
                        }
                        .padding(.vertical, 5)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }

            VStack(spacing: 4) {
                Button("Remove from my calendar", role: .destructive) { answer(.no, keep: false) }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.error)
                    .disabled(busy)
                Text("\(hostName) sees it as Can’t go.").font(.caption).foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func answerButton(_ rsvp: SharedPlan.Rsvp, _ label: String) -> some View {
        Button { answer(rsvp) } label: { RsvpPill(text: label, on: mine == rsvp) }
            .buttonStyle(.plain)
            .disabled(busy)
    }

    /// "Ask every time": the choice opens right by this button (35.7, 36.6).
    private var cantGoButton: some View {
        Button {
            if CantGo.current == .ask { askingCantGo = true } else { answer(.no) }
        } label: {
            RsvpPill(text: "❌ Can’t go", on: mine == .no)
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .confirmationDialog("Can’t go to \(title)", isPresented: $askingCantGo, titleVisibility: .visible) {
            Button("Keep it, crossed out") { answer(.no, keep: true) }
            Button("Take it off", role: .destructive) { answer(.no, keep: false) }
        }
    }

    private struct Person { let id: String; let name: String; let said: String }

    private var everyone: [Person] {
        if let plan {
            return plan.people.filter { !$0.guest || $0.rsvp != nil }.map { person in
                let said = person.host ? "Hosting" : Self.said(person.rsvp)
                return Person(id: person.accountId ?? person.id, name: person.name, said: said)
            }
        }
        guard let share else { return [] }
        return share.members.map { member in
            let said: String
            if member.id == share.createdBy {
                said = "Hosting"
            } else {
                switch member.status {
                case "going": said = Self.said(.yes)
                case "maybe": said = Self.said(.maybe)
                case "declined": said = Self.said(.no)
                default: said = Self.said(nil)
                }
            }
            return Person(id: member.id, name: member.me ? "You" : member.displayName, said: said)
        }
    }

    static func said(_ rsvp: SharedPlan.Rsvp?) -> String {
        switch rsvp {
        case .yes: return "✅ Going"
        case .maybe: return "🤔 Maybe"
        case .no: return "❌ Can’t go"
        case nil: return "⏳ No answer yet"
        }
    }

    private func answer(_ rsvp: SharedPlan.Rsvp, keep: Bool? = nil) {
        busy = true
        problem = nil
        let removing = rsvp == .no && keep == false
        Task {
            defer { busy = false }
            do {
                try await RsvpCard.send(rsvp, to: source, keep: keep)
                Haptics.success()
                if removing { onRemoved?() }
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    /// Sends my answer for a friend's event or an occasion.
    static func send(_ rsvp: SharedPlan.Rsvp, to source: AnswerNeeded.Source, keep: Bool? = nil) async throws {
        switch source {
        case .share(let id):
            guard let share = ItemStore.shared.share(for: id) else { return }
            try await Friends.shared.answer(share, rsvp, keep: keep)
        case .plan(let id):
            guard let plan = SharedPlans.shared.plan(id) else { return }
            try await SharedPlans.shared.rsvp(plan, rsvp, keep: keep)
        }
    }
}

/// One of ✅ Yes · 🤔 Maybe · ❌ Can't go.
struct RsvpPill: View {
    let text: String
    let on: Bool

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 38)
            .foregroundStyle(on ? Theme.onPrimary : Theme.text)
            .background(on ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Tapping an invite I haven't answered (an outline on the calendar, a row on Home).
struct AnswerSheet: View {
    let answer: AnswerNeeded
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(answer.title).font(.system(size: 26, weight: .heavy)).foregroundStyle(Theme.text)
                    Text(subtitle).font(.subheadline).foregroundStyle(Theme.secondaryText)
                    RsvpCard(source: answer.source) { dismiss() }
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
        }
        .tint(Theme.primary)
    }

    /// "Sat, Dec 19 · 5 – 6 PM · Leo's · Leo invited you".
    private var subtitle: String {
        let item = answer.item
        var parts: [String] = []
        if let start = item.startAt {
            var when = AddDraft.dayLabel(start, calendar: .current)
            if item.timePrecision == .exact {
                when += " · " + (item.endAt.map { AddDraft.spanLabel(start, $0, calendar: .current) }
                                 ?? AddDraft.timeLabel(start, calendar: .current))
            }
            parts.append(when)
        }
        if let place = item.location, !place.isEmpty { parts.append(place) }
        parts.append("\(answer.hostName) invited you")
        return parts.joined(separator: " · ")
    }
}

// MARK: - 36.3 Home: Answer needed

/// Up top on Home: invites waiting on me, answered right there.
struct AnswerNeededSection: View {
    @Environment(ItemStore.self) private var store
    @State private var plans = SharedPlans.shared
    @State private var opened: AnswerNeeded?
    @State private var busy: String?
    let now: Date

    var body: some View {
        // Read so this redraws when invites or occasions change.
        let _ = (store.shares.count, plans.plans.count)
        let waiting = AnswerNeeded.current(now: now)
        if !waiting.isEmpty {
            Section {
                ForEach(waiting) { answer in
                    VStack(alignment: .leading, spacing: 10) {
                        Button { opened = answer } label: {
                            HStack(spacing: 10) {
                                Avatar(name: answer.hostName, id: answer.hostId, size: 38)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(answer.title).font(.body.weight(.bold)).foregroundStyle(Theme.text)
                                    Text(answer.detail(now: now, calendar: .current))
                                        .font(.footnote).foregroundStyle(Theme.secondaryText).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        HStack(spacing: 6) {
                            pill(answer, .yes, "✅ Yes")
                            pill(answer, .maybe, "🤔 Maybe")
                            pill(answer, .no, "❌ Can’t")
                        }
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Text("⏳ ANSWER NEEDED · \(waiting.count)")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Theme.primary)
            }
            .listRowBackground(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.primary, lineWidth: 2)))
            .sheet(item: $opened) { AnswerSheet(answer: $0).environment(store) }
        }
    }

    private func pill(_ answer: AnswerNeeded, _ rsvp: SharedPlan.Rsvp, _ label: String) -> some View {
        Button {
            busy = answer.id
            Task {
                defer { busy = nil }
                try? await RsvpCard.send(rsvp, to: answer.source)
                Haptics.success()
            }
        } label: {
            RsvpPill(text: label, on: false)
        }
        .buttonStyle(.borderless)
        .disabled(busy == answer.id)
    }
}

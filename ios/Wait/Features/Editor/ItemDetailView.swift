import MapKit
import SwiftUI

/// What opens when I tap something: the details at a glance, the place on a small
/// map, and the few things I'd do from here. Edit opens the editor.
struct ItemDetailView: View {
    let itemId: String
    /// The editor version I first opened, in case it's gone from the list (deleted).
    let fallback: Item
    /// A later date of a repeat, opened from the calendar: shown, skipped or deleted on its own.
    var occurrence: Date? = nil
    let onEdit: () -> Void

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var item: Item { store.items.first { $0.id == itemId } ?? fallback }
    /// The repeat's date I'm on: a later one, or nil for the real (next) one.
    private var laterDate: Date? {
        guard let occurrence, item.repeatRule != nil,
              !Repeats.isOwnDay(item, occurrence, calendar: .current) else { return nil }
        return occurrence
    }
    /// What's shown: the item, or the repeat on the later date I opened.
    private var shown: Item { laterDate.map { Repeats.occurrence(of: item, at: $0) } ?? item }
    /// The date Skip and Delete act on.
    private var thisDate: Date { laterDate ?? item.startAt ?? Date() }
    @State private var asksRepeatDelete = false
    @State private var confirmsDrop = false
    /// "Ask every time" (36.6): keep it crossed out, or take it off.
    @State private var asksCantGo = false
    @State private var confirmsDelete = false
    private var isOpen: Bool { item.status == .open || item.status == .waiting }

    /// How tall it all is, so the sheet can fit it (see ItemEditorView).
    var onHeight: (CGFloat) -> Void = { _ in }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    infoCard
                    if item.kind == .plan, isOpen, rsvpSource == nil {
                        LevelPicker(item: item)
                    }
                    WakeUpRow(item: item)
                    if let rsvpSource {
                        // Someone else's: Yes · Maybe · Can't go, changed anytime (36.2).
                        RsvpCard(source: rsvpSource) { dismiss() }
                    }
                    SharedEventBlock(item: item)
                    SharedPlanBlock(itemId: item.id)
                    sessionsBlock
                    LinkedCard(end: .item(item.id))
                    noteBlock
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 16)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    // + the bar on top and the buttons at the bottom.
                    onHeight(height + 170)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) { actions }
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .fontWeight(.semibold)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Edit", action: onEdit)
                        .fontWeight(.semibold)
                }
            }
        }
        .tint(Theme.primary)
    }

    // MARK: - Parts

    /// The date tile, the title and its tags.
    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            if let start = shown.startAt, item.timePrecision != .none {
                DateTile(date: start)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(item.title)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .strikethrough(item.status == .done || item.status == .dropped)
                    .fixedSize(horizontal: false, vertical: true)
                FlowTags(tags: tags)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var tags: [String] {
        var tags = [Self.kindLabel(item.kind)]
        if item.kind == .plan {
            switch item.firmness {
            case .locked: tags.append("🔒 Locked")
            case .tentative: tags.append("Maybe")
            case .flexible: break
            }
        }
        tags.append(item.importance == .must ? "Has to happen" : "Nice to have")
        if Areas.enabled, let area = item.area, area != .personal { tags.append(area.title) }
        switch item.status {
        case .done: tags.append("Done ✓")
        case .dropped where isCrossed: tags.append(rsvpSource != nil ? "Can’t go" : hasStarted ? "Didn’t go" : "Can’t go")
        case .dropped: tags.append("Dropped")
        default: break
        }
        return tags
    }

    /// When, repeat, waiting on, where (with its map) and who, as one card of rows.
    private var infoCard: some View {
        VStack(spacing: 0) {
            if let due = shown.dueAt {
                infoRow("flag", Deadlines.label(due, now: Date(), calendar: .current),
                        detail: Deadlines.countdown(to: due, now: Date(), calendar: .current))
                divider
            }
            if let deadline = deadlineItem {
                infoRow("checklist", "For \(deadline.title)",
                        detail: deadline.dueAt.map { Deadlines.label($0, now: Date(), calendar: .current) })
                divider
            }
            if let plan = store.plan(for: item) {
                infoRow("link", "For \(plan.title)",
                        detail: Links.detail(.item(plan), entries: store.entries, now: Date(), calendar: .current))
                divider
            }
            infoRow("calendar", whenText, detail: whenDetail)
            if isOpen, item.timePrecision != .none {
                divider
                infoRow("bell", Reminders.summary(
                    Reminders.choice(for: item, planning: SetupAnswers.current().planning), keep: item.keepReminding),
                        detail: item.reminders == nil ? "From how you plan · Edit to change" : "Picked for this one")
            }
            if let rule = item.repeatRule {
                divider
                repeatRow(rule)
            }
            if let waitingOn = item.waitingOn, !waitingOn.isEmpty {
                divider
                infoRow("hourglass", "Waiting on \(waitingOn)")
            }
            if let place = item.place {
                divider
                PlaceMapPreview(place: place)
            }
            if let link = DetailLinks.find(location: item.location, note: nil, place: item.place).first {
                if item.place == nil { divider }
                PlaceRow(link: link, place: item.place, location: item.location)
            }
            if let people = item.people, !people.isEmpty {
                divider
                infoRow("person.2", people.joined(separator: ", "))
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// "Every Thursday", what this date is, and the dates that are off, each with a
    /// way back; "Keep it going" when it has an end.
    private func repeatRow(_ rule: RepeatRule) -> some View {
        let skipped = Repeats.skippedDays(of: item, calendar: .current)
        let day = Date.FormatStyle().month(.abbreviated).day()
        let detail: String = laterDate != nil ? "This is one date of it. The rest stay as they are."
            : skipped.isEmpty ? "Finishing or skipping one brings the next"
            : "Not on " + skipped.map { $0.formatted(day) }.joined(separator: ", ")
        return HStack(alignment: .top, spacing: 14) {
            IconBubble(systemName: "repeat")
            VStack(alignment: .leading, spacing: 2) {
                Text(Repeats.describe(rule, start: item.startAt, calendar: .current))
                    .foregroundStyle(Theme.text)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                if isOpen {
                    ForEach(skipped.prefix(3), id: \.self) { date in
                        Button("Bring \(date.formatted(day)) back") {
                            store.bringBack(item, on: date)
                            Haptics.success()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                        .padding(.top, 4)
                    }
                    if rule.until != nil {
                        Button("Keep it going") {
                            store.keepGoing(item)
                            Haptics.success()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                        .padding(.top, 4)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var divider: some View {
        Divider().padding(.leading, 52)
    }

    private func infoRow(_ icon: String, _ text: String, detail: String? = nil) -> some View {
        HStack(spacing: 14) {
            IconBubble(systemName: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .foregroundStyle(Theme.text)
                if let detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    /// The deadline this work session is for.
    private var deadlineItem: Item? {
        guard let id = item.sessionFor else { return nil }
        return store.items.first { $0.id == id }
    }

    /// For a deadline: its work sessions, and a button to book (or rebook) them.
    @ViewBuilder
    private var sessionsBlock: some View {
        if let due = item.dueAt {
            let sessions = store.sessions(for: item)
            VStack(alignment: .leading, spacing: 10) {
                Text("Work sessions")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                if sessions.isEmpty {
                    Text(brand: "None yet. wait. can find time for it in the days before it's due.")
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(sessions) { session in
                    HStack(spacing: 10) {
                        Image(systemName: session.status == .done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(session.status == .done ? Theme.primary : Theme.secondaryText)
                        Text(session.startAt.map {
                            $0.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
                        } ?? "No time")
                            .foregroundStyle(session.status == .done ? Theme.secondaryText : Theme.text)
                            .strikethrough(session.status == .done)
                        Spacer(minLength: 0)
                    }
                }
                if isOpen, due > Date() {
                    Menu {
                        ForEach(1...Deadlines.maxSessions, id: \.self) { count in
                            Button(count == 1 ? "1 session" : "\(count) sessions") {
                                let booked = store.planSessions(for: item, count: count)
                                if booked.isEmpty { Haptics.light() } else { Haptics.success() }
                            }
                        }
                    } label: {
                        Label(sessions.contains { $0.status == .open } ? "Plan them again" : "Plan work sessions",
                              systemImage: "calendar.badge.clock")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.primary)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    @ViewBuilder
    private var noteBlock: some View {
        if let note = item.note, !note.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Note")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                Text(note)
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(DetailLinks.find(location: nil, note: note)) { link in
                    DetailLinkRow(link: link)
                }
            }
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    /// What to do with it, in one row of small buttons, so none of them reads as "close
    /// this page" (that's Close, top left). A plan that hasn't started can't be done yet;
    /// dropping a plan asks first.
    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 8) {
            if isOpen, let laterDate {
                // A later date of a repeat: only that date moves, skips or goes.
                if Repeats.dayAfter(item, from: laterDate, now: Date(), calendar: .current) != nil {
                    action("Next day", "arrow.turn.up.right") { store.moveToNextDay(item, from: laterDate) }
                }
                action("Skip", "forward.end") { store.skip(item, on: laterDate) }
                repeatDeleteButton
            } else if isOpen {
                if !isUpcomingPlan {
                    action("Done", "checkmark.circle", tinted: true) { store.complete(item) }
                }
                if item.timePrecision != .none {
                    action("Tomorrow", "arrow.turn.up.right") {
                        store.pushToTomorrow(item)
                    }
                }
                if item.repeatRule != nil {
                    // Skip covers Can't go on a repeat.
                    action("Skip", "forward.end") { store.drop(item) }
                    repeatDeleteButton
                } else if rsvpSource != nil {
                    // Answered with the card above.
                    EmptyView()
                } else if item.kind == .plan {
                    Button { cantGo() } label: {
                        actionLabel(hasStarted ? "Didn’t go" : "Can’t go", "minus.circle", tinted: false)
                    }
                    .buttonStyle(.plain)
                    // Right by the button, not in the middle of the screen (35.7).
                    .confirmationDialog(hasStarted ? "Didn’t go to \(item.title)?" : "Can’t go to \(item.title)?",
                                        isPresented: $asksCantGo, titleVisibility: .visible) {
                        Button("Keep it, crossed out") { keepCrossedOut() }
                        Button("Take it off", role: .destructive) { takeOff() }
                    }
                    .modifier(dropDialog)
                } else {
                    Button {
                        confirmsDrop = true
                    } label: {
                        actionLabel("Drop it", "minus.circle", tinted: false)
                    }
                    .buttonStyle(.plain)
                    .modifier(dropDialog)
                }
            } else if isCrossed {
                // Crossed out (36.5): back on, or gone for good.
                if let rsvpSource {
                    Button {
                        Task { try? await RsvpCard.send(.yes, to: rsvpSource) }
                        Haptics.success()
                        dismiss()
                    } label: { actionLabel("Going after all", "arrow.uturn.backward", tinted: true) }
                    .buttonStyle(.plain)
                } else {
                    action("Bring back", "arrow.uturn.backward", tinted: true) { store.reopen(item) }
                }
                Button { confirmsDelete = true } label: { actionLabel("Delete", "trash", tinted: false) }
                    .buttonStyle(.plain)
                    .confirmationDialog("Delete \(item.title)?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) {
                            if let rsvpSource {
                                Task { try? await RsvpCard.send(.no, to: rsvpSource, keep: false) }
                            } else {
                                store.delete(item)
                            }
                            Haptics.success()
                            dismiss()
                        }
                    } message: {
                        Text("It comes off your calendar.")
                    }
            } else {
                action("Bring back", "arrow.uturn.backward", tinted: true) { store.reopen(item) }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Theme.background)
    }

    /// Delete on a repeat asks which: only this date, this and all after, or the whole series.
    private var repeatDeleteButton: some View {
        let rule = item.repeatRule
        let day = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()
        let last = Repeats.lastBefore(item, thisDate, calendar: .current)
        let described = rule.map { Repeats.describe($0, start: item.startAt, calendar: .current) } ?? ""
        let repeats: String = described.prefix(1).lowercased() + String(described.dropFirst())
        let lastLine: String = last.map { "With this and all after, \($0.formatted(day)) is the last one. " } ?? ""
        return Button { asksRepeatDelete = true } label: { actionLabel("Delete", "trash", tinted: false) }
            .buttonStyle(.plain)
            .confirmationDialog("Delete \(item.title)?", isPresented: $asksRepeatDelete, titleVisibility: .visible) {
                Button("Only this one · \(thisDate.formatted(day))") {
                    store.deleteOne(item, on: thisDate)
                    Haptics.success()
                    dismiss()
                }
                if last != nil {
                    Button("This and all after") {
                        store.deleteFrom(item, on: thisDate)
                        Haptics.success()
                        dismiss()
                    }
                }
                Button("The whole series", role: .destructive) {
                    store.delete(item)
                    Haptics.success()
                    dismiss()
                }
            } message: {
                Text("It repeats \(repeats). \(lastLine)Past ones stay done.")
            }
    }

    /// "Drop it?" / "Can't make it?", right by the button that asked (35.7).
    private var dropDialog: DropDialog {
        let shared = store.share(for: item.id).flatMap { $0.isGoing && !$0.others.isEmpty ? $0 : nil }
        return DropDialog(
            isPresented: $confirmsDrop,
            title: item.kind == .plan ? "Can’t make \(item.title)?" : "Drop \(item.title)?",
            button: item.kind == .plan ? "Yes, take it off" : "Drop it",
            message: shared.map { "\($0.others.map(\.displayName).joined(separator: ", ")) will see you can’t make it. It stays on their plans." }
                ?? "It comes off your plans and its reminders stop.",
            perform: takeOff)
    }

    /// Off my plans. Shared: everyone on it sees I can't make it.
    private func takeOff() {
        if let share = store.share(for: item.id), share.isGoing, !share.others.isEmpty {
            let share = share
            let dropped = item
            Task {
                // Offline: at least off my plans; I can still leave it from its details later.
                do { try await Friends.shared.answer(share, .no, keep: false) } catch { store.drop(dropped) }
            }
        } else {
            store.drop(item)
        }
        Haptics.success()
        dismiss()
    }

    /// Someone else's event or occasion I was invited to: answered with the RSVP card.
    private var rsvpSource: AnswerNeeded.Source? {
        if let plan = SharedPlans.shared.plan(forItem: item.id), !plan.isHost, plan.state == .decided {
            return .plan(plan.id)
        }
        if let share = store.share(for: item.id), share.kind == .event, !share.others.isEmpty,
           share.members.first(where: { $0.id == share.createdBy })?.me == false {
            return .share(share.id)
        }
        return nil
    }

    private var isCrossed: Bool { item.crossedOut == true }

    /// Started already: "Didn't go" (36.5), not "Can't go".
    private var hasStarted: Bool {
        guard let start = item.startAt else { return false }
        return start <= Date()
    }

    /// Can't go / Didn't go on my own plan, the way my setting says (36.6).
    private func cantGo() {
        switch CantGo.current {
        case .keep: keepCrossedOut()
        case .remove: confirmsDrop = true
        case .ask: asksCantGo = true
        }
    }

    private func keepCrossedOut() {
        if let share = store.share(for: item.id), share.isGoing, !share.others.isEmpty {
            let share = share
            let kept = item
            Task {
                do { try await Friends.shared.answer(share, .no, keep: true) } catch { store.crossOut(kept) }
            }
        } else {
            store.crossOut(item)
        }
        Haptics.success()
        dismiss()
    }

    /// A plan with a time that hasn't started: nothing to mark done yet.
    private var isUpcomingPlan: Bool {
        guard item.kind == .plan, item.timePrecision != .none, let start = item.startAt else { return false }
        return start > Date()
    }

    private func action(_ title: String, _ icon: String, tinted: Bool = false,
                        _ perform: @escaping () -> Void) -> some View {
        Button {
            perform()
            Haptics.success()
            dismiss()
        } label: {
            actionLabel(title, icon, tinted: tinted)
        }
        .buttonStyle(.plain)
    }

    private func actionLabel(_ title: String, _ icon: String, tinted: Bool) -> some View {
        // Icon over a short word, so three fit side by side without cutting off.
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
            Text(title)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(tinted ? Theme.primarySoft : Theme.surfaceSecondary,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .foregroundStyle(tinted ? Theme.onPrimarySoft : Theme.text)
    }

    /// "Today · in 3 hours", "Tomorrow", "In 5 days", "2 days ago".
    private var whenDetail: String? {
        guard item.timePrecision != .none, let start = shown.startAt else { return nil }
        let now = Date()
        let day = ItemFormat.relativeDay(start, now: now)
        if item.timePrecision == .exact, start > now, start.timeIntervalSince(now) < 12 * 3600 {
            return "\(day) · \(Today.countdown(to: start, now: now))"
        }
        return day
    }

    // MARK: - Words

    /// "Mon, Dec 7 · 7:00 – 8:30 PM", "Mon, Dec 7 – Sun, Dec 13", "No date".
    private var whenText: String {
        let item = shown
        guard item.timePrecision != .none, let start = item.startAt else { return "No date" }
        let day = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()
        switch item.timePrecision {
        case .range:
            guard let end = item.endAt else { return start.formatted(day) }
            return "\(start.formatted(day)) – \(end.formatted(day))"
        case .exact, .partOfDay:
            let time = ItemFormat.timeOfDay(for: item).map { " · \($0)" } ?? ""
            return start.formatted(day) + time
        case .day, .none:
            return start.formatted(day)
        }
    }

    static func kindLabel(_ kind: Item.Kind) -> String {
        switch kind {
        case .task: return "To-do"
        case .plan: return "Plan"
        case .loop: return "Waiting on"
        case .money: return "Money"
        case .recurring: return "Recurring"
        }
    }
}

/// An SF Symbol in a soft circle, for detail rows.
private struct IconBubble: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.body.weight(.medium))
            .foregroundStyle(Theme.primary)
            .frame(width: 34, height: 34)
            .background(Theme.surfaceSecondary, in: Circle())
    }
}

/// "📍 Dr. Patel · 5th Ave   Directions ›": opens in the Maps app I picked.
private struct PlaceRow: View {
    let link: DetailLink
    let place: Place?
    let location: String?

    /// "Summit Gym" over "200 Oak Ave, Riverton"; just the address when the
    /// place is a street address itself (no "200 Oak Ave" twice).
    private var name: String {
        guard let place else { return location ?? "" }
        return place.address.localizedCaseInsensitiveContains(place.name) ? place.label : place.name
    }

    private var address: String? {
        guard let place, !place.address.localizedCaseInsensitiveContains(place.name) else { return nil }
        return place.address
    }

    var body: some View {
        DetailLinkRow(link: link) {
            HStack(spacing: 14) {
                IconBubble(systemName: "mappin.and.ellipse")
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                    if let address, !address.isEmpty, address != name {
                        Text(address)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Text("Directions")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.primary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Tags that wrap onto a second line when they don't fit.
private struct FlowTags: View {
    let tags: [String]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(tags, id: \.self) { tag in
                Text(tag)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Theme.surfaceSecondary, in: Capsule())
                    .foregroundStyle(Theme.text)
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                y += row + spacing
                x = 0
                row = 0
            }
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                y += row + spacing
                x = bounds.minX
                row = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}

/// A "Drop it?" that opens from the button it's on, not the middle of the screen (35.7).
struct DropDialog: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let button: String
    let message: String
    let perform: () -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(title, isPresented: $isPresented, titleVisibility: .visible) {
            Button(button, role: .destructive, action: perform)
            Button("Keep it", role: .cancel) {}
        } message: {
            Text(message)
        }
    }
}

/// Locked · Flexible · Maybe on a plan's page: one tap changes how sure it is,
/// and its reminders follow right away.
struct LevelPicker: View {
    let item: Item

    @Environment(ItemStore.self) private var store

    private static let levels: [Item.Firmness] = [.locked, .flexible, .tentative]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How sure is it?")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
            HStack(spacing: 4) {
                ForEach(Self.levels, id: \.self) { level in
                    let on = item.firmness == level
                    Button {
                        guard !on else { return }
                        Haptics.light()
                        var changed = item
                        changed.firmness = level
                        changed.updatedAt = Date()
                        store.update(changed)
                    } label: {
                        Text(ItemFormat.levelLabel(level))
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(on ? Theme.primary : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(4)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.outline))
            Text(ItemFormat.levelDetail(item.firmness))
                .font(.subheadline)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

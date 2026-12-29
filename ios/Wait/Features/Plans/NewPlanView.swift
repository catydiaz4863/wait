import SwiftUI

/// Making a shared plan, as in the mocks:
/// 34.10 what it is, how people vote, the questions → 34.18 / 34.19 how long, moving on,
/// about how many → 34.2 who's invited, the link, the address.
/// The plan is made on the server when you get to "who's invited", so the link is real
/// before you share it; invites (and their notifications) go when you tap Send.
struct NewPlanView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SharedPlanDraft
    @State private var step = Step.what
    @State private var made: SharedPlan?
    @State private var busy = false
    @State private var problem: String?
    @State private var plans = SharedPlans.shared
    /// From the Add form: "‹ Event" goes back to a plain event instead of Cancel.
    private let onBack: (() -> Void)?

    enum Step { case what, timing, invite }

    init(draft: SharedPlanDraft = .starter, onBack: (() -> Void)? = nil) {
        _draft = State(initialValue: draft)
        self.onBack = onBack
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch step {
                    case .what: NewPlanWhat(draft: $draft)
                    case .timing: NewPlanTiming(draft: $draft)
                    case .invite: NewPlanInvite(draft: $draft, plan: made)
                    }
                    if let problem {
                        Text(problem).font(.footnote).foregroundStyle(Theme.error)
                    }
                    button
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle(step == .invite ? "Invite" : "New occasion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step == .timing {
                        Button { step = .what } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel("Back")
                    } else if step == .what, let onBack {
                        Button { onBack() } label: { Label("Event", systemImage: "chevron.left").labelStyle(.titleAndIcon) }
                            .accessibilityLabel("Back to a plain event")
                    } else if step == .what {
                        Button("Cancel") { dismiss() }
                    }
                }
            }
        }
        .tint(Theme.primary)
        .interactiveDismissDisabled(step != .what)
    }

    @ViewBuilder
    private var button: some View {
        switch step {
        case .what where draft.dayIsSet:
            Button(busy ? "One sec…" : "Next: who’s invited →") { make() }
                .buttonStyle(FunButtonStyle())
                .disabled(!draft.isReady || busy)
                .opacity(draft.isReady ? 1 : 0.5)
        case .what:
            Button("Next: how long →") { step = .timing }
                .buttonStyle(FunButtonStyle())
                .disabled(!draft.isReady)
                .opacity(draft.isReady ? 1 : 0.5)
            if !draft.isReady {
                Text("Give it a name and at least 2 options for each question.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText).frame(maxWidth: .infinity)
            }
        case .timing:
            Button(busy ? "One sec…" : "Next: who’s invited →") { make() }
                .buttonStyle(FunButtonStyle())
                .disabled(busy)
        case .invite:
            Button(busy ? "One sec…" : draft.invite.isEmpty ? "Done" : "Send to \(draft.invite.count) 🎉") { send() }
                .buttonStyle(FunButtonStyle())
                .disabled(busy)
        }
    }

    private func make() {
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            do {
                var first = draft
                first.invite = []
                made = try await plans.create(first)
                step = .invite
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func send() {
        guard let made else { return dismiss() }
        busy = true
        Task {
            defer { busy = false }
            do {
                let current = plans.plan(made.id) ?? made
                let address = draft.address.trimmingCharacters(in: .whitespacesAndNewlines)
                let area = draft.area.trimmingCharacters(in: .whitespacesAndNewlines)
                if address != (current.address ?? "") || area != (current.area ?? "")
                    || (current.addressMode == "everyone") != draft.everyoneSeesAddress {
                    try await plans.setAddress(current, address: address, area: area, everyone: draft.everyoneSeesAddress)
                }
                if !draft.invite.isEmpty { try await plans.invite(current, friends: Array(draft.invite)) }
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

extension SharedPlanDraft {
    /// A new occasion: the day set (37.6). "Let them vote" starts with which day, then
    /// what time, with no options yet.
    static var starter: SharedPlanDraft {
        var draft = SharedPlanDraft()
        draft.dayIsSet = true
        draft.questions = [
            .init(kind: .day, text: "Which day?", options: []),
            .init(kind: .time, text: "What time?", options: []),
        ]
        return draft
    }
}

// MARK: - 34.10 What it is, how people vote, the questions

private struct NewPlanWhat: View {
    @Binding var draft: SharedPlanDraft
    @State private var adding: AddOption?
    @State private var typed = ""
    @State private var askingOther = false
    @State private var otherQuestion = ""

    private static let emojis = ["🎉", "🎄", "🎂", "🍕", "🍻", "☕️", "🎬", "🏖️", "🏂", "🎁", "💃", "🍽️"]

    struct AddOption: Identifiable {
        let question: UUID
        let kind: SharedPlan.Kind
        var id: UUID { question }
    }

    var body: some View {
        hero

        Text("When is it?").font(.system(size: 17, weight: .heavy)).padding(.horizontal, 4)
        HStack(spacing: 8) {
            ChoiceTile(icon: "📅", title: "Day’s set", detail: "You pick it. They RSVP.",
                       selected: draft.dayIsSet) { draft.dayIsSet = true }
            ChoiceTile(icon: "🗳", title: "Let them vote", detail: "Options for the day, time or place.",
                       selected: !draft.dayIsSet) { draft.dayIsSet = false }
        }
        .fixedSize(horizontal: false, vertical: true)

        if draft.dayIsSet {
            OccasionWhenWhere(draft: $draft)
        } else {
            votingSetup
        }
    }

    /// The sparkly top (37.6): the name, and the emoji to tap and change.
    private var hero: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("", text: $draft.title, prompt: Text("Name it: Posada, Ski trip…").foregroundStyle(.white.opacity(0.7)), axis: .vertical)
                .font(.system(size: 26, weight: .black))
                .textInputAutocapitalization(.words)
                .padding(.trailing, 64)
            Text(draft.dayIsSet ? "🎊 An occasion · tap the emoji to change it" : "🗳 They vote · \(voteLine)")
                .font(.subheadline)
                .opacity(0.95)
        }
        .foregroundStyle(.white)
        .tint(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background {
            ZStack {
                PlanLook.gradient
                RadialGradient(colors: [.white.opacity(0.35), .clear], center: UnitPoint(x: 0.85, y: 0.15), startRadius: 0, endRadius: 140)
                Sparkles()
            }
        }
        .overlay(alignment: .topTrailing) {
            Menu {
                ForEach(Self.emojis, id: \.self) { emoji in Button(emoji) { draft.emoji = emoji } }
            } label: {
                Text(draft.emoji.isEmpty ? "🎉" : draft.emoji)
                    .font(.system(size: 46))
                    .rotationEffect(.degrees(12))
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 3)
                    .padding(10)
            }
            .accessibilityLabel("Change the emoji")
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    /// "day first, then time".
    private var voteLine: String {
        let names = draft.questions.map { Self.short($0).lowercased() }
        guard let first = names.first else { return "add a question" }
        if names.count == 1 { return "on the \(first)" }
        return draft.inRounds ? "\(first) first, then \(names[1])" : "all at once"
    }

    @ViewBuilder
    private var votingSetup: some View {
        if draft.questions.count > 1 {
            Text("How should people vote?").font(.system(size: 17, weight: .heavy)).padding(.horizontal, 4)
            HStack(spacing: 8) {
                ChoiceTile(icon: "⚡", title: "All at once", detail: "Everyone answers every question in one go.",
                           selected: !draft.inRounds) { draft.inRounds = false }
                ChoiceTile(icon: "🪜", title: "In rounds", detail: roundsDetail,
                           selected: draft.inRounds) { draft.inRounds = true }
            }
            .fixedSize(horizontal: false, vertical: true)
        }

        Text("What are you asking?").font(.system(size: 17, weight: .heavy)).padding(.horizontal, 4)
        ForEach(Array(draft.questions.enumerated()), id: \.element.id) { index, question in
            questionCard(index, question)
        }
        Menu {
            Button("📍 Where?") { addQuestion(.place, "Where?") }
            if !draft.questions.contains(where: { $0.kind == .day }) { Button("📅 Which day?") { addQuestion(.day, "Which day?") } }
            if !draft.questions.contains(where: { $0.kind == .time }) { Button("⏰ What time?") { addQuestion(.time, "What time?") } }
            Button("🗳 Something else…") { otherQuestion = ""; askingOther = true }
        } label: {
            HStack(spacing: 4) {
                Text("+ Ask something else").font(.body.weight(.bold)).foregroundStyle(Theme.primary)
                Text("📍 where, 🍽 food…").font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(12)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.border, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
        }
        .disabled(draft.questions.count >= 4)
        .sheet(item: $adding) { add in
            AddOptionSheet(kind: add.kind) { option in
                guard let index = draft.questions.firstIndex(where: { $0.id == add.question }) else { return }
                if !draft.questions[index].options.contains(where: { $0.label == option.label }), draft.questions[index].options.count < 12 {
                    draft.questions[index].options.append(option)
                    if draft.questions[index].kind == .day { draft.questions[index].options.sort { ($0.value ?? "") < ($1.value ?? "") } }
                    if draft.questions[index].kind == .time { draft.questions[index].options.sort { ($0.value ?? "") < ($1.value ?? "") } }
                }
            }
            .presentationDetents([.medium])
        }
        .alert("Ask something else", isPresented: $askingOther) {
            TextField("Like: What should we eat?", text: $otherQuestion)
            Button("Add") {
                let text = otherQuestion.trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { addQuestion(.other, text) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var roundsDetail: String {
        let names = draft.questions.map { Self.short($0) }
        return names.count == 2 ? "\(names[0]) first. Once it’s picked, \(names[1].lowercased())."
            : "\(names[0]) first. Once it’s picked, \(names[1].lowercased()), then \(names[2...].map { $0.lowercased() }.joined(separator: ", "))."
    }

    private static func short(_ question: SharedPlanDraft.Question) -> String {
        switch question.kind {
        case .day: "Day"
        case .time: "Time"
        case .place: "Place"
        case .other: question.text.replacingOccurrences(of: "?", with: "")
        }
    }

    private func questionCard(_ index: Int, _ question: SharedPlanDraft.Question) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if draft.inRounds && draft.questions.count > 1 { PlanTag(text: "ROUND \(index + 1)") }
                Text("\(Self.icon(question.kind)) \(question.text)").font(.body.weight(.bold))
                Spacer()
                Menu {
                    Button("Remove this question", role: .destructive) { draft.questions.remove(at: index) }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(Theme.secondaryText).frame(width: 30, height: 30)
                }
                .accessibilityLabel("More for \(question.text)")
            }
            FlowLayout(spacing: 6) {
                ForEach(question.options, id: \.label) { option in
                    PlanChip(text: option.label, selected: true)
                        .contextMenu {
                            Button("Remove", role: .destructive) {
                                draft.questions[index].options.removeAll { $0.label == option.label }
                            }
                        }
                }
                Button {
                    adding = AddOption(question: question.id, kind: question.kind)
                } label: {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.primary)
                        .frame(width: 34, height: 34)
                        .overlay(Circle().stroke(Theme.border, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                }
                .accessibilityLabel("Add an option")
            }
            if question.options.count < 2 {
                Text("Add at least 2. Press and hold one to remove it.").font(.caption).foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    static func icon(_ kind: SharedPlan.Kind) -> String {
        switch kind {
        case .day: "📅"
        case .time: "⏰"
        case .place: "📍"
        case .other: "🗳"
        }
    }

    private func addQuestion(_ kind: SharedPlan.Kind, _ text: String) {
        guard draft.questions.count < 4 else { return }
        draft.questions.append(.init(kind: kind, text: text, options: []))
    }
}

/// Adding one option: a day from the calendar, a time, or words.
struct AddOptionSheet: View {
    let kind: SharedPlan.Kind
    let onAdd: (SharedPlan.Option) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date = Calendar.current.startOfDay(for: Date().addingTimeInterval(86_400))
    @State private var time = Calendar.current.date(bySettingHour: 19, minute: 0, second: 0, of: Date()) ?? Date()
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                switch kind {
                case .day:
                    DatePicker("Day", selection: $date, in: Date()..., displayedComponents: .date)
                        .datePickerStyle(.graphical)
                case .time:
                    DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                case .place, .other:
                    TextField(kind == .place ? "Like: Marlowe’s" : "An option", text: $text)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Add an option")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        if let option { onAdd(option) }
                        dismiss()
                    }
                    .disabled(option == nil)
                }
            }
        }
    }

    private var option: SharedPlan.Option? {
        switch kind {
        case .day:
            return .init(label: date.formatted(.dateTime.weekday(.abbreviated).day()), value: Self.day.string(from: date))
        case .time:
            return .init(label: Self.timeLabel(time), value: Self.hourMinute.string(from: time))
        case .place, .other:
            let clean = text.trimmingCharacters(in: .whitespaces)
            return clean.isEmpty ? nil : .init(label: String(clean.prefix(60)))
        }
    }

    /// "10 AM", "7:30 PM".
    static func timeLabel(_ time: Date) -> String {
        let minute = Calendar.current.component(.minute, from: time)
        return minute == 0 ? time.formatted(.dateTime.hour()) : time.formatted(.dateTime.hour().minute())
    }

    static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static let hourMinute: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()
}

// MARK: - 34.18 / 34.19 How long, moving on, about how many

private struct NewPlanTiming: View {
    @Binding var draft: SharedPlanDraft
    @State private var custom = false
    @State private var customEnd = Date().addingTimeInterval(10 * 86_400)

    private static let lengths: [(String, TimeInterval)] = [("3 days", 3 * 86_400), ("1 week", 7 * 86_400), ("2 weeks", 14 * 86_400)]
    private var rounds: Bool { draft.inRounds && draft.questions.count > 1 }

    var body: some View {
        PlanCard(title: "⏳ The poll lasts") {
            FlowLayout(spacing: 6) {
                ForEach(Self.lengths, id: \.0) { label, length in
                    PlanChip(text: label, selected: !custom && draft.length == length) { custom = false; draft.length = length }
                }
                PlanChip(text: "📆 Custom", selected: custom) { custom = true; draft.length = customEnd.timeIntervalSinceNow }
            }
            if custom {
                DatePicker("Decided by", selection: $customEnd, in: Date().addingTimeInterval(3600)...Date().addingTimeInterval(60 * 86_400))
                    .onChange(of: customEnd) { _, end in draft.length = end.timeIntervalSinceNow }
            }
            Text("Everything’s decided by **\(Date().addingTimeInterval(draft.length).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))**\(draft.automatic ? "." : " at the latest.")")
                .font(.subheadline).foregroundStyle(Theme.secondaryText)
        }
        if rounds {
            PlanCard(title: "⏭ Moving to the next round") {
                HStack(spacing: 8) {
                    ChoiceTile(icon: "✨", title: "Automatic", detail: "I split the \(lengthName) between the rounds.",
                               selected: draft.automatic) { draft.automatic = true }
                    ChoiceTile(icon: "✋", title: "I’ll move it along", detail: "You decide when each round ends.",
                               selected: !draft.automatic) { draft.automatic = false }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            PlanCard(title: "🗓 Your rounds") {
                ForEach(Array(draft.questions.enumerated()), id: \.element.id) { index, question in
                    roundRow(index, question)
                }
                Text(draft.automatic
                     ? "I nudge anyone who hasn’t voted 👋 halfway through each round. Missed a round? They just vote in the next one."
                     : "No round deadlines and no automatic nudges. You get **3 👋 nudges** to send when you want.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
        }
        PlanCard(title: "👥 About how many people?") {
            HStack(spacing: 14) {
                Spacer()
                stepperButton("minus") { draft.expected = max(2, draft.expected - 1) }
                Text("\(draft.expected)").font(.system(size: 40, weight: .black)).frame(minWidth: 70).monospacedDigit()
                stepperButton("plus") { draft.expected = min(500, draft.expected + 1) }
                Spacer()
            }
            Text(brand: "Not everyone has wait., so this is how I know it’s a clear win (\((draft.expected + 1) / 2) votes).")
                .font(.subheadline).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
    }

    private var lengthName: String {
        Self.lengths.first { $0.1 == draft.length }.map { $0.0 == "1 week" ? "week" : $0.0 } ?? "time"
    }

    private func roundRow(_ index: Int, _ question: SharedPlanDraft.Question) -> some View {
        let spans = draft.rounds()
        let span = spans.indices.contains(index) ? spans[index] : nil
        let dates: String = if draft.automatic, let span {
            "\(span.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())) – \(span.end.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
        } else {
            index == 0 ? "Starts \(Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))" : "After round \(index)"
        }
        let note: String = if draft.automatic, let span {
            span.end.timeIntervalSince(span.start) >= 86_400
                ? "👋 \(span.start.addingTimeInterval(span.end.timeIntervalSince(span.start) / 2).formatted(.dateTime.weekday(.abbreviated)))" : ""
        } else {
            "Until you tap ⏭"
        }
        return HStack(spacing: 10) {
            Text("\(index + 1)")
                .font(.body.weight(.heavy)).foregroundStyle(Theme.onPrimary)
                .frame(width: 28, height: 28).background(Theme.primary, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("\(NewPlanWhat.icon(question.kind)) \(question.text)").font(.body.weight(.bold))
                Text(dates).font(.caption).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            Text(note).font(.caption).foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(index == 0 ? Theme.primarySoft : Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func stepperButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3.weight(.bold)).foregroundStyle(Theme.text)
                .frame(width: 44, height: 44).background(Theme.surfaceSecondary, in: Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(symbol == "plus" ? "More people" : "Fewer people")
    }
}

// MARK: - 34.2 Who's invited, the link, the address

private struct NewPlanInvite: View {
    @Binding var draft: SharedPlanDraft
    let plan: SharedPlan?
    @State private var friends = Friends.shared
    @State private var plans = SharedPlans.shared
    @State private var problem: String?

    var body: some View {
        if !CircleText.usable(ItemStore.shared.circles, available: friends.friends).isEmpty {
            PlanCard(title: nil) {
                CircleChips(selected: $draft.invite, available: friends.friends)
            }
        }
        PlanCard(title: nil) {
            Text(draft.invite.isEmpty ? "FRIENDS ON WAIT." : "FRIENDS ON WAIT. · \(draft.invite.count) PICKED")
                .font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
            if friends.friends.isEmpty {
                Text("No friends yet. Add them with their code in You, or share the link below.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
            } else {
                FlowLayout(spacing: 4) {
                    ForEach(friends.friends) { friend in
                        FriendToggle(friend: friend, on: draft.invite.contains(friend.id)) {
                            if draft.invite.contains(friend.id) { draft.invite.remove(friend.id) } else { draft.invite.insert(friend.id) }
                        }
                    }
                }
                if let note = CircleChips.leftOut(selected: draft.invite, available: friends.friends,
                                                  circles: ItemStore.shared.circles) {
                    Text(note).font(.caption).foregroundStyle(Theme.secondaryText)
                }
            }
        }
        PlanCard(title: nil) {
            Toggle(isOn: Binding(get: { live?.link != nil }, set: setLink)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.dayIsSet ? "🔗 Anyone with the link can answer" : "🔗 Anyone with the link can vote")
                        .font(.body.weight(.semibold))
                    Text("Off unless you turn it on. Can’t be searched.").font(.footnote).foregroundStyle(Theme.secondaryText)
                }
            }
            if live?.link != nil {
                // O2: guests have no account, so one person could vote twice under two names.
                Text("Anyone who gets the link can \(draft.dayIsSet ? "answer" : "vote"), even twice with a different name. Share it with people you trust.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            if let current = live, let url = plans.shareURL(for: current) {
                Text("\(Self.message(for: current))\n\(url.absoluteString)")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                ShareLink(item: url, message: Text(Self.message(for: current))) {
                    Text("Share link").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.error) }
        }
        PlanCard(title: nil) {
            Text("WHO SEES THE ADDRESS?").font(.caption.weight(.bold)).tracking(0.5).foregroundStyle(Theme.secondaryText)
            HStack(spacing: 6) {
                PlanChip(text: "Everyone", selected: draft.everyoneSeesAddress) { draft.everyoneSeesAddress = true }
                PlanChip(text: "I approve each one", selected: !draft.everyoneSeesAddress) { draft.everyoneSeesAddress = false }
            }
            TextField("Address (optional)", text: $draft.address, axis: .vertical)
                .textContentType(.fullStreetAddress)
                .padding(10)
                .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            TextField("Area they see first, like East Austin", text: $draft.area)
                .padding(10)
                .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(draft.everyoneSeesAddress
                 ? "Everyone invited sees the address, guests too."
                 : "Guests and people who aren’t your friends see the area until you say yes.")
                .font(.footnote).foregroundStyle(Theme.secondaryText)
        }
    }

    /// The plan as the server last sent it (the link changes after it's made).
    private var live: SharedPlan? { plan.flatMap { plans.plan($0.id) } ?? plan }

    /// "Hey y'all, vote on the posada date 🎄".
    static func message(for plan: SharedPlan) -> String {
        if plan.mode == .rsvp {
            let when = plan.summary.isEmpty ? "" : " · \(plan.summary)"
            return "You’re invited: \(plan.fullTitle)\(when). Are you in?"
        }
        let what = plan.openQuestions.first.map { $0.kind == .day ? "date" : $0.kind == .time ? "time" : "plan" } ?? "plan"
        return "Hey y’all, vote on the \(plan.title.lowercased()) \(what) \(plan.emoji)".trimmingCharacters(in: .whitespaces)
    }

    private func setLink(_ on: Bool) {
        draft.link = on
        guard let plan = live else { return }
        Task {
            do { try await plans.setLink(plan, on: on) } catch { problem = error.localizedDescription }
        }
    }
}

// MARK: - 37.6 Occasion with the day set: when and where

private struct OccasionWhenWhere: View {
    @Binding var draft: SharedPlanDraft

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("🗓").font(.system(size: 20)).frame(width: 26)
                DatePicker("Day", selection: $draft.day, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                    .labelsHidden()
                Spacer(minLength: 4)
                if let time = draft.time {
                    DatePicker("Time", selection: Binding(get: { time }, set: { draft.time = $0 }), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    Button { draft.time = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("All day")
                } else {
                    Button("Add a time") {
                        draft.time = WhenSelection.firstTime(on: draft.day, now: Date(), calendar: .current)
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            .padding(.vertical, 10)
            Divider()
            HStack(spacing: 12) {
                Text("📍").font(.system(size: 20)).frame(width: 26)
                TextField("Where (optional)", text: $draft.place)
            }
            .padding(.vertical, 12)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

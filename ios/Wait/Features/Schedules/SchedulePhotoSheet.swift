import PhotosUI
import SwiftUI

/// "📸 Add from a photo" (38.9): snap or pick my schedule, wait. reads the times, and I
/// check each day before anything changes. Only the days in the photo change; past
/// shifts and later days stay. The photo is read once, then thrown away.
struct SchedulePhotoSheet: View {
    let scheduleId: String

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var picked: [PhotosPickerItem] = []
    @State private var showsCamera = false
    @State private var reading = false
    @State private var review: SchedulePhoto.Review?
    @State private var problem: String?
    /// What wait. couldn't read for sure (W1): "I couldn't read Tuesday's start time."
    @State private var unsure: String?
    /// Reading a photo uses the AI, so it needs the same yes as the chat.
    @AppStorage(AIConsent.key) private var aiConsent = false
    @State private var asksConsent = false

    private var schedule: Schedule? { store.schedules.first { $0.id == scheduleId && $0.isCurrent } }

    var body: some View {
        NavigationStack {
            Group {
                if let schedule {
                    if let review {
                        reviewList(review, schedule: schedule)
                    } else {
                        start(schedule)
                    }
                } else {
                    ContentUnavailableView("That schedule is gone", systemImage: "calendar.badge.exclamationmark")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(review == nil ? "Add from a photo" : "Check it")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sheet(isPresented: $asksConsent) { AIConsentSheet() }
            .fullScreenCover(isPresented: $showsCamera) {
                CameraPicker { photo in
                    if let image = CaptureImage(photo) { read(image.jpeg) }
                }
                .ignoresSafeArea()
            }
            .onChange(of: picked) { _, items in
                guard let item = items.first else { return }
                picked = []
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = CaptureImage(data: data) {
                        read(image.jpeg)
                    } else {
                        problem = "That photo didn't open. Try another?"
                    }
                }
            }
        }
        .tint(Theme.primary)
    }

    // MARK: Pick a photo

    private func start(_ schedule: Schedule) -> some View {
        Form {
            Section {
                if reading {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Reading your \(schedule.name) schedule…")
                    }
                    .padding(.vertical, 6)
                } else if !aiConsent {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Reading a photo uses AI chat, which is off.")
                            .foregroundStyle(Theme.text)
                        Text("Turn it on, or type your days in on the schedule page instead.")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .padding(.vertical, 4)
                    Button("Turn on AI chat") { asksConsent = true }
                    Button("Type them in instead") { dismiss() }
                } else {
                    if CameraPicker.isAvailable {
                        Button { showsCamera = true } label: {
                            Label("📸 Take a photo", systemImage: "camera")
                        }
                    }
                    PhotosPicker(selection: $picked, maxSelectionCount: 1, matching: .images) {
                        Label("🖼 Choose a photo or screenshot", systemImage: "photo.on.rectangle")
                    }
                }
            } header: {
                Text(schedule.name)
            } footer: {
                Text("You'll see every day before anything changes. Only the days in the photo are added or changed: past shifts and later days stay as they are.")
            }
            if let problem {
                Section {
                    Text(problem).foregroundStyle(Theme.warning)
                }
            }
            Section {
                Label("The photo is read once for the times, then thrown away. It's never saved.", systemImage: "lock.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func read(_ jpeg: Data) {
        guard let schedule else { return }
        // Never send the photo without the AI yes (the buttons are hidden then, but be sure).
        guard AIConsent.given else {
            asksConsent = true
            return
        }
        reading = true
        problem = nil
        unsure = nil
        Task {
            defer { reading = false }
            do {
                let context = ScheduleContext.build([schedule], now: Date(), calendar: .current)
                let plan = try await CaptureService.plan(
                    SchedulePhoto.prompt(for: schedule), images: [jpeg], context: [:], schedules: context)
                let changes = CaptureMapper.scheduleChanges(
                    plan.scheduleActions, context: context, now: Date(), calendar: .current)
                let question = plan.question.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let read = changes.first(where: { $0.after.id == schedule.id })?.after else {
                    // Nothing readable: say why (too blurry, cut off) when wait. said so.
                    problem = question.isEmpty
                        ? "I couldn't find any shifts in that one. It may be too blurry or cut off. Try a clearer photo, or type them in."
                        : "\(question) Try a clearer photo, or type them in."
                    return
                }
                unsure = question.isEmpty ? nil : question
                let found = SchedulePhoto.review(
                    mine: schedule, read: read, today: Habits.dayKey(Date(), calendar: .current), calendar: .current)
                if found.rows.isEmpty {
                    problem = unsure.map { "\($0) Everything else in that photo is already on your schedule." }
                        ?? "Everything in that photo is already on your schedule ✨"
                } else {
                    withAnimation { review = found }
                }
            } catch CaptureService.CaptureError.offline {
                problem = "You're offline. Try again once you're back, or type your days in."
            } catch {
                problem = "Couldn't read it right now. Try again, or type your days in."
            }
        }
    }

    // MARK: Check it

    private func reviewList(_ review: SchedulePhoto.Review, schedule: Schedule) -> some View {
        Form {
            if let unsure {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(unsure).font(.body.weight(.semibold))
                            Text("Only what I could read for sure is below. Add the rest on the schedule page, or try a clearer photo.")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    } icon: {
                        Image(systemName: "eye.trianglebadge.exclamationmark").foregroundStyle(Theme.warning)
                    }
                }
            }
            Section {
                ForEach(review.rows) { row in
                    HStack(spacing: 12) {
                        Text(dayLabel(row.day))
                            .font(.body.weight(.bold))
                            .frame(width: 76, alignment: .leading)
                        Text(row.hours)
                        Spacer(minLength: 4)
                        Text(row.status == .new ? "NEW" : "CHANGED")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(row.status == .new ? Theme.primary : Theme.warning)
                    }
                }
            } header: {
                Text("From your photo · \(range(review.rows))")
            }

            ForEach(review.rows.filter { $0.status == .changed }) { row in
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(dayLabel(row.day)) was \(row.was ?? "")").font(.body.weight(.bold))
                        Text("The photo says \(row.hours). It'll use the photo.")
                            .font(.footnote)
                    }
                    .listRowBackground(Theme.primarySoft)
                }
            }

            Section {
                Button {
                    store.save(review.merged)
                    Haptics.success()
                    dismiss()
                } label: {
                    Text("Add these shifts")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section {
                Text("Days before \(firstDay(review.rows)) stay exactly as they were: your past shifts are your history. Days after stay too. Only the days above are added or changed.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            } header: {
                Text("What it never touches")
            }
        }
    }

    private func dayLabel(_ key: String) -> String {
        guard let date = Habits.date(fromKey: key, calendar: .current) else { return key }
        return date.formatted(.dateTime.weekday(.abbreviated).day())
    }

    private func firstDay(_ rows: [SchedulePhoto.Row]) -> String {
        guard let key = rows.first?.day, let date = Habits.date(fromKey: key, calendar: .current) else { return "these" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// "Dec 21 – 27"
    private func range(_ rows: [SchedulePhoto.Row]) -> String {
        guard let first = rows.first?.day, let last = rows.last?.day,
              let a = Habits.date(fromKey: first, calendar: .current),
              let b = Habits.date(fromKey: last, calendar: .current) else { return "" }
        if first == last { return a.formatted(.dateTime.month(.abbreviated).day()) }
        return "\(a.formatted(.dateTime.month(.abbreviated).day())) – \(b.formatted(.dateTime.month(.abbreviated).day()))"
    }
}

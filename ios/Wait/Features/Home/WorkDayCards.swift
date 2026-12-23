import SwiftUI

/// Home's work and school cards (38.3, 38.5): "You work today · 7 AM – 3 PM" up top with
/// a bar that fills as the shift goes, a wake-up offer for an early one, and "Your shifts
/// end Saturday" when it's time to add the next ones. Days off are a small line.
struct WorkDaySection: View {
    let now: Date

    @Environment(ItemStore.self) private var store
    @AppStorage(WorkDay.earlyWakeKey) private var earlyWake = true
    @AppStorage(WorkDay.askNextKey) private var askNext = true
    /// Bumped by No thanks, so the offer goes away right away.
    @State private var declinedVersion = 0
    @State private var photoFor: PhotoTarget?
    @State private var typing: Schedule?

    private let calendar = Calendar.current

    var body: some View {
        let schedules = store.typedSchedules.filter { $0.deletedAt == nil }
        if !schedules.isEmpty {
            let today = WorkDay.today(schedules, now: now, calendar: calendar)
            let early = earlyWake ? WorkDay.nextEarly(
                schedules, now: now, wakes: WakeUpCenter.itemIds(), declined: declined, calendar: calendar) : nil
            let ending = askNext ? schedules.compactMap { schedule in
                WorkDay.endsSoon(schedule, now: now, calendar: calendar).map { (schedule, $0) }
            }.first : nil

            if today != nil || early != nil || ending != nil || WorkDay.isDayOff(schedules, now: now, calendar: calendar) {
                Section {
                    if let today {
                        todayCard(today, schedules: schedules)
                    } else if WorkDay.isDayOff(schedules, now: now, calendar: calendar) {
                        Text("🌴 Day off")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                            .listRowBackground(Color.clear)
                    }
                    if let early { earlyCard(early) }
                    if let ending { endingCard(ending.0, last: ending.1) }
                }
                .sheet(item: $photoFor) { target in
                    SchedulePhotoSheet(scheduleId: target.id)
                        .environment(store)
                }
                .sheet(item: $typing) { schedule in
                    ScheduleEditorView(schedule: schedule)
                        .environment(store)
                }
            }
        }
    }

    private var declined: Set<String> {
        _ = declinedVersion
        return ScheduleNotes.declined()
    }

    // MARK: You work today

    private func todayCard(_ today: WorkDay.Today, schedules: [Schedule]) -> some View {
        let block = today.block
        let look = schedules.first { $0.id == block.scheduleId }.map { ScheduleLook.of($0, among: schedules) } ?? .bold
        let school = block.area == .school
        let hours = "\(WorkDay.clock(block.start, calendar: calendar)) – \(WorkDay.clock(block.end, calendar: calendar))"
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(school ? "🎓" : "💼").font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(school ? "School" : "You work") today · \(hours)")
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                    Text("\(block.name) · \(today.line)")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            GeometryReader { geometry in
                Capsule().fill(Theme.surfaceSecondary)
                    .overlay(alignment: .leading) {
                        Capsule().fill(look.stripe)
                            .frame(width: max(geometry.size.width * today.progress, today.progress > 0 ? 8 : 0))
                    }
            }
            .frame(height: 8)
            .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .overlay(alignment: .leading) {
            Rectangle().fill(look.stripe).frame(width: 5).padding(.leading, -20)
        }
        .listRowBackground(Theme.surface)
        .accessibilityElement(children: .combine)
    }

    // MARK: An early one

    private func earlyCard(_ block: Schedules.Block) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("⏰ Early one \(block.start.formatted(.dateTime.weekday(.wide))) · \(WorkDay.clock(block.start, calendar: calendar))")
                .font(.headline)
                .foregroundStyle(Theme.onPrimarySoft)
            Text("Want a wake-up the night before?")
                .font(.footnote)
                .foregroundStyle(Theme.onPrimarySoft)
            HStack(spacing: 8) {
                Button {
                    let item = WorkDay.standIn(block, calendar: calendar)
                    Task {
                        if await WakeUpCenter.shared.set(for: item) {
                            NotificationScheduler.shared.reschedule(items: store.items)
                            AppRouter.shared.wakeSetupItemId = item.id
                        }
                    }
                } label: {
                    Label("Wake me up", systemImage: "alarm")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Theme.primary, in: Capsule())
                        .foregroundStyle(Theme.onPrimary)
                }
                Button {
                    ScheduleNotes.decline(WorkDay.shiftId(block, calendar: calendar))
                    withAnimation { declinedVersion += 1 }
                    NotificationScheduler.shared.reschedule(items: store.items)
                } label: {
                    Text("No thanks")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Theme.surface, in: Capsule())
                        .foregroundStyle(Theme.text)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
        .listRowBackground(Theme.primarySoft)
    }

    // MARK: Shifts run out

    private func endingCard(_ schedule: Schedule, last: Date) -> some View {
        let when = calendar.isDate(last, inSameDayAs: now) ? "today" : last.formatted(.dateTime.weekday(.wide))
        return VStack(alignment: .leading, spacing: 8) {
            Text("📸 Your \(schedule.area == .school ? "classes" : "shifts") end \(when)")
                .font(.headline)
                .foregroundStyle(Theme.onPrimarySoft)
            Text(brand: "Add next week so wait. can plan around it.")
                .font(.footnote)
                .foregroundStyle(Theme.onPrimarySoft)
            HStack(spacing: 8) {
                Button {
                    photoFor = PhotoTarget(id: schedule.id)
                } label: {
                    Label("From a photo", systemImage: "camera")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Theme.primary, in: Capsule())
                        .foregroundStyle(Theme.onPrimary)
                }
                Button {
                    typing = schedule
                } label: {
                    Label("Type it", systemImage: "pencil")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Theme.surface, in: Capsule())
                        .foregroundStyle(Theme.text)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
        .listRowBackground(Theme.primarySoft)
    }
}

/// A schedule the photo flow is for.
struct PhotoTarget: Identifiable, Equatable {
    let id: String
}

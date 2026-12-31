import SwiftUI

/// Once per calendar, when its name sounds like work or school: "Is “Starbucks shifts”
/// your Starbucks hours?" Yes: its events become those hours (nothing typed twice).
/// Changeable any time in Settings → Calendars ("Used as").
struct CalendarAskCard: View {
    @Environment(ItemStore.self) private var store
    @State private var phone = CalendarService.shared
    @State private var picking = false

    var body: some View {
        if !store.isTesting, let ask = CalendarMirror.toAsk(phone.calendars, prefs: phone.prefs) {
            let info = ask.0
            let area = ask.1
            let matching = store.schedules.filter { $0.area == area && $0.isCurrent }
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        Text(area == .school ? "🎓" : "💼").font(.title2)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(question(info, area: area, matching: matching))
                                .font(.body.weight(.semibold))
                            Text("Your “\(info.title)” calendar looks like \(area == .school ? "school" : "work"). Say yes and wait. uses it as your \(area == .school ? "class" : "work") hours, so you don't type them twice.")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    HStack(spacing: 8) {
                        pill("Yes", solid: true) {
                            if matching.count == 1, let only = matching.first {
                                link(info, to: only)
                            } else if matching.isEmpty {
                                link(info, to: newSchedule(info, area: area))
                            } else {
                                picking = true
                            }
                        }
                        pill("No", solid: false) {
                            withAnimation { _ = phone.prefs.asked.insert(info.id) }
                        }
                    }
                    if area == .work && matching.count == 1 {
                        Button("It's a different job…") { link(info, to: newSchedule(info, area: .work)) }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.primary)
                            .frame(maxWidth: .infinity)
                            .buttonStyle(.borderless)
                    }
                }
                .padding(.vertical, 6)
                .listRowBackground(Theme.surface)
                .confirmationDialog("Which one is it?", isPresented: $picking, titleVisibility: .visible) {
                    ForEach(matching) { schedule in
                        Button(schedule.name) { link(info, to: schedule) }
                    }
                    Button("A new one") { link(info, to: newSchedule(info, area: area)) }
                }
            }
        }
    }

    private func question(_ info: CalendarMirror.Info, area: Item.Area, matching: [Schedule]) -> String {
        if area == .school { return "Is “\(info.title)” your class schedule?" }
        if matching.count == 1, let only = matching.first { return "Is “\(info.title)” your \(only.name) hours?" }
        return "Is “\(info.title)” your work schedule?"
    }

    private func pill(_ title: String, solid: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(solid ? Theme.primary : Theme.primarySoft, in: Capsule())
                .foregroundStyle(solid ? Theme.onPrimary : Theme.primary)
        }
        .buttonStyle(.borderless)
    }

    private func link(_ info: CalendarMirror.Info, to schedule: Schedule) {
        withAnimation {
            phone.prefs.usedAs[info.id] = schedule.id
            phone.prefs.asked.insert(info.id)
        }
        Haptics.success()
    }

    private func newSchedule(_ info: CalendarMirror.Info, area: Item.Area) -> Schedule {
        let schedule = Schedule(name: info.title, area: area)
        store.save(schedule)
        return schedule
    }
}

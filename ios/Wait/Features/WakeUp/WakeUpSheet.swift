import SwiftUI

/// Setting up (or changing) the wake-up for one plan: when the alarm goes off, and
/// how long the check-in chat keeps me company.
struct WakeUpSheet: View {
    let itemId: String

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var center = WakeUpCenter.shared
    @State private var wakeAt = Date()
    @State private var minutes = WakeUp.defaultMinutes
    @State private var denied = false
    @State private var loaded = false

    static let minuteChoices = [10, 15, 20, 30, 45]

    private var item: Item? { store.items.first { $0.id == itemId } }
    private var wake: WakeUp? { center.wake(for: itemId) }

    var body: some View {
        NavigationStack {
            Form {
                if let item, let start = item.startAt {
                    Section {
                        DatePicker("Wake me at", selection: $wakeAt,
                                   in: ...start, displayedComponents: [.hourAndMinute])
                        Picker("Stay with me for", selection: $minutes) {
                            ForEach(Self.minuteChoices, id: \.self) { Text("\($0) min").tag($0) }
                        }
                    } header: {
                        Text("\(item.title) · \(start.formatted(.dateTime.weekday(.wide).hour().minute()))")
                    } footer: {
                        Text("A real alarm with its own sound, even on silent. Then wait. checks in every few minutes until you've been up long enough. Stopping the alarm doesn't count, only answering does. Miss a check-in and it rings again.")
                    }

                    if denied {
                        Section {
                            Label("wait. isn't allowed to set alarms. Turn it on in Settings → wait. → Alarms.",
                                  systemImage: "alarm.waves.left.and.right")
                                .foregroundStyle(Theme.warning)
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                Link("Open Settings", destination: url)
                            }
                        }
                    } else if !WakeAlarms.isSupported {
                        Section {
                            Label("Wake-ups need iOS 26 or later.", systemImage: "iphone")
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }

                    if wake != nil {
                        Section {
                            Button("Turn off wake-up", role: .destructive) {
                                Task {
                                    await center.turnOff(itemId)
                                    NotificationScheduler.shared.reschedule(items: store.items)
                                    dismiss()
                                }
                            }
                        }
                    }
                } else {
                    Text("This plan needs a time for a wake-up.")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(wake == nil ? "Wake me up" : "Wake-up ✓")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(wake == nil ? "Set" : "Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(item?.startAt == nil || !WakeAlarms.isSupported)
                }
            }
            .onAppear(perform: load)
        }
        .tint(Theme.primary)
    }

    private func load() {
        guard !loaded, let item, let start = item.startAt else { return }
        loaded = true
        wakeAt = wake?.wakeAt ?? WakeUps.defaultWakeAt(for: start, calendar: .current)
        minutes = wake?.minutes ?? center.lastMinutes
        if !Self.minuteChoices.contains(minutes) { minutes = WakeUp.defaultMinutes }
        denied = WakeAlarms.permission() == .denied
    }

    private func save() {
        guard let item, let start = item.startAt else { return }
        // The picker shows only the time: put it on the plan's day (or the day before, for a past-midnight plan).
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute], from: wakeAt)
        var at = calendar.date(bySettingHour: time.hour ?? 7, minute: time.minute ?? 0, second: 0, of: start) ?? wakeAt
        if at > start { at = calendar.date(byAdding: .day, value: -1, to: at) ?? at }
        Task {
            if await center.set(for: item, wakeAt: at, minutes: minutes) {
                NotificationScheduler.shared.reschedule(items: store.items)
                Haptics.success()
                dismiss()
            } else {
                denied = true
                Haptics.light()
            }
        }
    }
}

/// On a morning plan's details: "⏰ Wake me up" or "⏰ Wake-up at 7:30 · 20 min".
struct WakeUpRow: View {
    let item: Item

    @State private var center = WakeUpCenter.shared
    @State private var showsSheet = false

    var body: some View {
        if item.kind == .plan, item.timePrecision == .exact, let start = item.startAt, start > Date(),
           item.status == .open {
            let wake = center.wake(for: item.id)
            Button {
                showsSheet = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: wake == nil ? "alarm" : "alarm.fill")
                        .foregroundStyle(Theme.primary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(wake == nil ? "Wake me up for this" : "Wake-up at \(wake!.wakeAt.formatted(date: .omitted, time: .shortened))")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.text)
                        Text(wake == nil
                             ? "An alarm that checks you're really up"
                             : "Then a \(wake!.minutes)-minute check-in chat")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showsSheet) {
                WakeUpSheet(itemId: item.id)
                    .presentationDetents([.medium, .large])
            }
        }
    }
}

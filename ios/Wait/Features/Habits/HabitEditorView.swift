import SwiftUI

/// Add or edit a habit: a name, an emoji, how many times a week, and optionally
/// where and when I usually do it (remembered, not booked unless I ask).
struct HabitEditorView: View {
    enum Target: Identifiable {
        case new
        case edit(Habit)

        var id: String {
            switch self {
            case .new: return "new"
            case .edit(let habit): return habit.id
            }
        }
    }

    let target: Target

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var emoji = "✨"
    @State private var customEmoji = ""
    @State private var perWeek = 3
    @State private var whereText = ""
    @State private var place: Place?
    @State private var confirmsDelete = false
    @State private var hasUsualTime = false
    @State private var usualStart = 18 * 60
    @State private var usualEnd = 19 * 60
    @State private var usualDays: Set<Int> = []
    @State private var onCalendar = false

    static let suggestions = ["🏋️", "🏃", "🚶", "🧘", "💧", "🪴", "📖", "✍️",
                              "🦷", "💊", "🛏️", "🥗", "🧹", "🎸", "☀️", "📵"]

    private var existing: Habit? {
        if case .edit(let habit) = target { return habit }
        return nil
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Gym, water the plants…", text: $name)
                        .listRowBackground(Theme.surface)
                } header: {
                    Text("Habit")
                }

                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 6) {
                        ForEach(Self.suggestions, id: \.self) { option in
                            Button {
                                emoji = option
                                Haptics.tap()
                            } label: {
                                Text(option)
                                    .font(.title2)
                                    .frame(width: 38, height: 38)
                                    .background(emoji == option ? Theme.primarySoft : Color.clear, in: Circle())
                                    .overlay(Circle().strokeBorder(emoji == option ? Theme.primary : Color.clear))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(emoji == option ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Theme.surface)
                    TextField("Or type any emoji", text: $customEmoji)
                        .listRowBackground(Theme.surface)
                        .onChange(of: customEmoji) { _, typed in
                            if let last = typed.last { emoji = String(last) }
                        }
                } header: {
                    Text("Icon · \(emoji)")
                }

                Section {
                    Picker("Times a week", selection: $perWeek) {
                        ForEach(Array(Habit.perWeekRange), id: \.self) { count in
                            Text("\(count)").tag(count)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Theme.surface)
                } header: {
                    Text("Times a week")
                } footer: {
                    Text("\(Habit(name: "", perWeek: perWeek).rhythm), on whatever days work. "
                         + "Missing a day never resets anything.")
                }

                Section {
                    PlaceField(prompt: "The gym, the park… (optional)", text: $whereText, place: $place)
                        .listRowBackground(Theme.surface)
                    if let place {
                        PlaceMapPreview(place: place, height: 140)
                            .listRowInsets(EdgeInsets())
                    }
                } header: {
                    Text("Where?")
                } footer: {
                    Text(place == nil
                         ? "Pick a place from the list to get directions in one tap."
                         : "To have wait. notice when you're here: Settings → Location → My places, then add it there.")
                }

                Section {
                    Toggle("Usual time", isOn: $hasUsualTime.animation())
                        .listRowBackground(Theme.surface)
                    if hasUsualTime {
                        DatePicker("From", selection: clock($usualStart), displayedComponents: .hourAndMinute)
                            .listRowBackground(Theme.surface)
                        DatePicker("To", selection: clock($usualEnd), displayedComponents: .hourAndMinute)
                            .listRowBackground(Theme.surface)
                    }
                    HStack(spacing: 6) {
                        ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { weekday in
                            let on = usualDays.contains(weekday)
                            Button {
                                if on { usualDays.remove(weekday) } else { usualDays.insert(weekday) }
                                Haptics.tap()
                            } label: {
                                Text(Calendar.current.veryShortWeekdaySymbols[weekday - 1])
                                    .font(.footnote.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                    .background(on ? Theme.primarySoft : Theme.surfaceSecondary, in: Capsule())
                                    .foregroundStyle(on ? Theme.onPrimarySoft : Theme.text)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Calendar.current.weekdaySymbols[weekday - 1])
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .listRowBackground(Theme.surface)
                    if hasUsualTime {
                        Toggle("Show on my calendar", isOn: $onCalendar)
                            .listRowBackground(Theme.surface)
                    }
                } header: {
                    Text("Usually (optional)")
                } footer: {
                    Text(hasUsualTime && onCalendar
                         ? "Shows as a soft band on your calendar, and wait. plans around it."
                         : "Just so wait. knows your routine (\"after the gym\"). It won't block your calendar unless you turn that on.")
                }

                let links = DetailLinks.find(location: nil, note: nil, place: place)
                if !links.isEmpty {
                    Section {
                        ForEach(links) { link in
                            DetailLinkRow(link: link)
                        }
                        .listRowBackground(Theme.surface)
                    }
                }

                if existing != nil {
                    Section {
                        Button("Delete habit", role: .destructive) { confirmsDelete = true }
                            .listRowBackground(Theme.surface)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(existing == nil ? "New habit" : "Edit habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(trimmedName.isEmpty)
                }
            }
            .confirmationDialog("Delete \(trimmedName)?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let existing { store.deleteHabit(existing) }
                    dismiss()
                }
            } message: {
                Text("It leaves Home. Its history stays in your backup.")
            }
        }
        .tint(Theme.primary)
        .onAppear {
            guard let existing else { return }
            name = existing.name
            emoji = existing.emoji
            perWeek = existing.perWeek
            place = existing.place
            whereText = existing.place?.label ?? existing.usualPlace ?? ""
            hasUsualTime = existing.hasUsualTime
            usualStart = existing.usualStart ?? usualStart
            usualEnd = existing.usualEnd ?? usualEnd
            usualDays = Set(existing.usualDays ?? [])
            onCalendar = existing.onCalendar ?? false
        }
    }

    /// Minutes from midnight as a time of day for the pickers.
    private func clock(_ minutes: Binding<Int>) -> Binding<Date> {
        let day = Calendar.current.startOfDay(for: Date())
        return Binding(
            get: { day.addingTimeInterval(TimeInterval(minutes.wrappedValue * 60)) },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            })
    }

    /// Typed text that isn't a picked place is kept as words ("Planet Fitness").
    private var typedPlace: String? {
        let typed = whereText.trimmingCharacters(in: .whitespacesAndNewlines)
        return chosenPlace == nil && !typed.isEmpty ? typed : nil
    }

    private func details(_ habit: inout Habit) {
        habit.usualPlace = typedPlace
        let timed = hasUsualTime && usualStart != usualEnd
        habit.usualStart = timed ? usualStart : nil
        habit.usualEnd = timed ? usualEnd : nil
        habit.usualDays = usualDays.isEmpty ? nil : usualDays.sorted()
        habit.onCalendar = timed && onCalendar ? true : (habit.onCalendar == nil ? nil : false)
    }

    /// Only a place picked from search; typed text alone isn't a place.
    private var chosenPlace: Place? {
        whereText.trimmingCharacters(in: .whitespaces).isEmpty ? nil : place
    }

    private func save() {
        if var habit = existing {
            habit.name = trimmedName
            habit.emoji = emoji
            habit.perWeek = perWeek
            habit.place = chosenPlace
            details(&habit)
            store.update(habit)
        } else if var habit = store.addHabit(name: trimmedName, emoji: emoji, perWeek: perWeek, place: chosenPlace) {
            details(&habit)
            if habit.usualPlace != nil || habit.usualStart != nil || habit.usualDays != nil || habit.onCalendar != nil {
                store.update(habit)
            }
        }
        Haptics.success()
        dismiss()
    }
}

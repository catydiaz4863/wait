import SwiftUI

/// Add or edit a habit: a name, an emoji, and how many times a week.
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
                         : "Soon, wait. can notice when you're here and log it for you (only if you turn on My places).")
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
            whereText = existing.place?.label ?? ""
        }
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
            store.update(habit)
        } else {
            store.addHabit(name: trimmedName, emoji: emoji, perWeek: perWeek, place: chosenPlace)
        }
        Haptics.success()
        dismiss()
    }
}

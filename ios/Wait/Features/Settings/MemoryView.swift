import SwiftUI

/// "What wait. knows about you": my day's hours, and every memory, grouped.
/// I can fix, delete or add anything, and turn learning off.
struct MemoryView: View {
    @Environment(ItemStore.self) private var store
    @State private var learns = ItemStore.learnsFromChats
    @State private var editing: Memory?
    @State private var adding = false
    @State private var confirmsForgetAll = false
    @State private var setsHours = Rhythm.savedHours() != nil
    @State private var start = Self.date(minutes: Rhythm.savedHours()?.start ?? Slotting.day.start)
    @State private var end = Self.date(minutes: Rhythm.savedHours()?.end ?? Slotting.day.end)

    var body: some View {
        let rhythm = Rhythm.hours(items: store.items, now: Date(), calendar: .current)

        Form {
            Section {
                Toggle("I'll set my hours", isOn: $setsHours)
                if setsHours {
                    DatePicker("Day starts", selection: $start, displayedComponents: .hourAndMinute)
                    DatePicker("Day ends", selection: $end, displayedComponents: .hourAndMinute)
                } else {
                    LabeledContent("Your day", value: Rhythm.label(rhythm.window))
                }
            } header: {
                Text("Your day")
            } footer: {
                Text(hoursFooter(rhythm.source))
            }

            ForEach(Memory.Category.allCases, id: \.self) { category in
                let memories = store.memories.filter { $0.category == category }
                if !memories.isEmpty {
                    Section {
                        ForEach(memories) { memory in
                            Button { editing = memory } label: {
                                HStack {
                                    Text(memory.text)
                                        .foregroundStyle(Theme.text)
                                    Spacer()
                                    if memory.source == .chat {
                                        Image(systemName: "bubble.left")
                                            .font(.caption)
                                            .foregroundStyle(Theme.secondaryText)
                                            .accessibilityLabel("Learned from the chat")
                                    }
                                }
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets { store.forget(memories[index]) }
                        }
                    } header: {
                        Label(category.title, systemImage: category.symbol)
                    }
                }
            }

            let loved = store.entries.filter { $0.lovedAt != nil && $0.deletedAt == nil }
                .sorted { ($0.lovedAt ?? .distantPast) > ($1.lovedAt ?? .distantPast) }
            if !loved.isEmpty {
                Section {
                    ForEach(loved) { entry in
                        HStack(spacing: 10) {
                            Image(systemName: "heart.fill")
                                .font(.caption)
                                .foregroundStyle(Theme.primary)
                            Text(entry.text)
                                .foregroundStyle(Theme.text)
                            Spacer()
                            if let kind = entry.place?.category, !kind.isEmpty {
                                Text(kind.capitalized)
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets { store.setLoved(loved[index], false) }
                    }
                } header: {
                    Label("Places you loved", systemImage: "heart")
                } footer: {
                    Text(brand: "From your lists. wait. suggests these first, and fits picks to the time of day: cafés for brunch, bars late at night.")
                }
            }

            if store.memories.isEmpty {
                Section {
                    Text("Nothing yet. Tell the chat things like \"Maya is my sister\" or \"I work 9 to 5\", or add them here.")
                        .foregroundStyle(Theme.secondaryText)
                }
            }

            Section {
                Button {
                    adding = true
                } label: {
                    Label("Add something", systemImage: "plus")
                }
                Toggle("Learn from what I tell you", isOn: $learns)
                if !store.memories.isEmpty {
                    Button("Forget everything", role: .destructive) { confirmsForgetAll = true }
                        .confirmationDialog("Forget everything wait. knows about you?", isPresented: $confirmsForgetAll,
                                            titleVisibility: .visible) {
                            Button("Forget everything", role: .destructive) { store.forgetAll() }
                        }
                }
            } footer: {
                Text(brand: "wait. uses these to understand you: who \"my sister\" is, when you're usually free, what you like. They're sent with what you tell the chat, like your schedule. wait. never keeps health, money or other sensitive details unless you ask it to.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("What wait. knows")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: learns) { _, on in ItemStore.learnsFromChats = on }
        .onChange(of: setsHours) { _, _ in saveHours() }
        .onChange(of: start) { _, _ in saveHours() }
        .onChange(of: end) { _, _ in saveHours() }
        .sheet(item: $editing) { memory in
            MemoryEditor(memory: memory) { store.update($0) }
        }
        .sheet(isPresented: $adding) {
            MemoryEditor(memory: Memory(text: "", source: .me)) { new in
                store.remember(new.text, category: new.category, source: .me)
            }
        }
    }

    private func hoursFooter(_ source: Rhythm.Source) -> String {
        switch source {
        case .mine:
            return "wait. puts to-dos in these hours when you don't say a time."
        case .learned(let count):
            return "Learned from when you finished \(count) things lately. wait. puts to-dos in these hours when you don't say a time."
        case .standard:
            return "wait. will learn your hours as you check things off. Until then it uses these."
        }
    }

    private func saveHours() {
        guard setsHours else { return Rhythm.save(nil) }
        let startMinutes = Self.minutes(start), endMinutes = Self.minutes(end)
        guard endMinutes > startMinutes else { return }
        Rhythm.save(Slotting.Window(start: startMinutes, end: endMinutes))
    }

    private static func date(minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60 % 24, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    private static func minutes(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

/// Edit or add one memory.
private struct MemoryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var memory: Memory
    let save: (Memory) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("e.g. Maya is my sister", text: $memory.text, axis: .vertical)
                Picker("Kind", selection: $memory.category) {
                    ForEach(Memory.Category.allCases, id: \.self) { category in
                        Label(category.title, systemImage: category.symbol).tag(category)
                    }
                }
            }
            .navigationTitle(memory.text.isEmpty ? "Add" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save(memory)
                        dismiss()
                    }
                    .disabled(memory.text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

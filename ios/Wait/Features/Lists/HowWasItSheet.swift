import SwiftUI

/// Checking one off on a keep list with ratings (48.6): "How was Bar Luce?". Rate it,
/// say if it was done together, add a note. Skip rating still checks it off.
struct HowWasItSheet: View {
    let entry: ListEntry
    let scales: [RatingScale]
    let shared: Bool
    let me: String

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var values: [String: Int]
    @State private var together: Bool
    @State private var note = ""

    init(entry: ListEntry, scales: [RatingScale], shared: Bool, me: String) {
        self.entry = entry
        self.scales = scales
        self.shared = shared
        self.me = me
        _values = State(initialValue: ListItems.mine(entry.ratings, me: me))
        _together = State(initialValue: entry.together ?? shared)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(scales) { scale in
                        RatingPicker(scale: scale, value: Binding(
                            get: { values[scale.id] ?? 0 },
                            set: { values[scale.id] = $0 }))
                    }
                }
                if shared {
                    Section {
                        Picker("Who went", selection: $together) {
                            Text("👥 Done together").tag(true)
                            Text("Just me").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                    } footer: {
                        Text("Everyone on the list rates on their own.")
                    }
                }
                Section {
                    TextField("Note (get the burrata)", text: $note, axis: .vertical)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("How was \(entry.text)?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Skip rating") { save(rated: false) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(rated: true) }
                        .fontWeight(.bold)
                }
            }
        }
        .tint(Theme.primary)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func save(rated: Bool) {
        var picked = ListItems.mine(entry.ratings, me: me)
        if rated {
            for scale in scales { picked[scale.id] = values[scale.id].flatMap { $0 > 0 ? $0 : nil } }
        }
        store.finish(entry, ratings: picked, together: shared ? together : nil,
                     note: rated ? note : nil, as: me)
        Haptics.success()
        dismiss()
    }
}

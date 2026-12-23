import SwiftUI

/// 🍳 A recipe (59.3): ingredients and steps inside one thing. Added by name like anything
/// else; open it to add ingredients and steps (paste a block and each line becomes one).
struct RecipeView: View {
    let entryId: String
    let looksOnly: Bool
    /// Opens the full editor.
    let onEdit: () -> Void

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var newIngredient = ""
    @State private var newStep = ""
    @State private var picking = false

    var body: some View {
        NavigationStack {
            if let entry = store.entries.first(where: { $0.id == entryId }) {
                content(entry)
            } else {
                Text("This is gone.")
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .tint(Theme.primary)
    }

    private func content(_ entry: ListEntry) -> some View {
        let ingredients = entry.ingredients ?? []
        let steps = entry.steps ?? []
        return List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(entry.text).font(.title2.weight(.heavy))
                    let chips = Recipes.chips(entry)
                    if !chips.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(chips, id: \.self) { chip in
                                Text(chip)
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Theme.surfaceSecondary, in: Capsule())
                            }
                        }
                    }
                    if let url = ListItems.url(entry.link ?? "") {
                        Link(destination: url) {
                            Label("Open \(ListItems.host(entry.link) ?? "link")", systemImage: "arrow.up.right.square")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }

            Section {
                ForEach(Array(ingredients.enumerated()), id: \.offset) { _, line in
                    Text(line)
                }
                .onDelete(perform: looksOnly ? nil : { offsets in
                    var changed = entry
                    var list = ingredients
                    list.remove(atOffsets: offsets)
                    changed.ingredients = list.isEmpty ? nil : list
                    store.update(changed)
                })
                if !looksOnly {
                    TextField("+ Ingredient (or paste a bunch)", text: $newIngredient, axis: .vertical)
                        .onSubmit { addIngredients(entry) }
                        .onChange(of: newIngredient) { _, text in
                            // A pasted block, or Return: each line becomes one.
                            if text.contains("\n") { addIngredients(entry) }
                        }
                }
            } header: {
                HStack {
                    Text("Ingredients · \(ingredients.count)")
                    Spacer()
                    if !ingredients.isEmpty {
                        Button("🛒 Add to a list") { picking = true }
                            .font(.subheadline.weight(.bold))
                            .textCase(nil)
                    }
                }
            }

            Section {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, line in
                    Text("\(index + 1). \(line)")
                }
                .onDelete(perform: looksOnly ? nil : { offsets in
                    var changed = entry
                    var list = steps
                    list.remove(atOffsets: offsets)
                    changed.steps = list.isEmpty ? nil : list
                    store.update(changed)
                })
                if !looksOnly {
                    TextField("+ Step (or paste them all)", text: $newStep, axis: .vertical)
                        .onSubmit { addSteps(entry) }
                        .onChange(of: newStep) { _, text in
                            if text.contains("\n") { addSteps(entry) }
                        }
                }
            } header: {
                Text("Steps · \(steps.count)")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !looksOnly {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Edit") {
                        dismiss()
                        onEdit()
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }.fontWeight(.bold)
            }
        }
        .sheet(isPresented: $picking) {
            AddToListSheet(entry: entry)
                .environment(store)
                .presentationDetents([.medium, .large])
        }
    }

    private func addIngredients(_ entry: ListEntry) {
        let lines = Recipes.lines(newIngredient)
        newIngredient = ""
        guard !lines.isEmpty else { return }
        var changed = entry
        changed.ingredients = (entry.ingredients ?? []) + lines
        store.update(changed)
    }

    private func addSteps(_ entry: ListEntry) {
        let lines = Recipes.lines(newStep, numbered: true)
        newStep = ""
        guard !lines.isEmpty else { return }
        var changed = entry
        changed.steps = (entry.steps ?? []) + lines
        store.update(changed)
    }
}

/// 59.4 🛒 Add to a list: pick what you need. Nothing is picked until you tap it, and
/// what's already on that list is marked.
struct AddToListSheet: View {
    let entry: ListEntry
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var targetId: String?
    @State private var picked: Set<Int> = []

    var body: some View {
        let lists = Recipes.targets(store.lists.filter { $0.deletedAt == nil && $0.id != entry.listId })
        let target = lists.first { $0.id == targetId } ?? lists.first
        let already = target.map { list in Set(store.entries(in: list).filter { !$0.isDone }.map { Recipes.key($0.text) }) } ?? []
        let ingredients = entry.ingredients ?? []
        NavigationStack {
            List {
                if let target {
                    Section {
                        Menu {
                            ForEach(lists) { list in
                                Button(list.name) { targetId = list.id }
                            }
                        } label: {
                            HStack {
                                Text("Add to").foregroundStyle(Theme.secondaryText)
                                Spacer()
                                Text(target.name).fontWeight(.bold)
                                Image(systemName: "chevron.up.chevron.down").font(.caption)
                            }
                        }
                    }
                    Section {
                        ForEach(Array(ingredients.enumerated()), id: \.offset) { index, line in
                            let on = picked.contains(index)
                            Button {
                                if on { picked.remove(index) } else { picked.insert(index) }
                                Haptics.tap()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(on ? Theme.primary : Theme.secondaryText)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(line).foregroundStyle(Theme.text)
                                        if already.contains(Recipes.key(line)) {
                                            Text("Already on \(target.name)")
                                                .font(.caption).foregroundStyle(Theme.secondaryText)
                                        }
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    } footer: {
                        if let share = store.share(for: target.id), !share.others.isEmpty {
                            Text("\(target.name) is shared: everyone on it will see them too.")
                        } else {
                            Text("Nothing is picked until you tap it.")
                        }
                    }
                } else {
                    Text("Make a list first, like Groceries.")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("What do you need?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                if let target {
                    Button(picked.isEmpty ? "Pick what you need" : "Add \(picked.count) to \(target.name)") {
                        for index in picked.sorted() where ingredients.indices.contains(index) {
                            store.addEntry(ingredients[index], to: target)
                        }
                        Haptics.success()
                        dismiss()
                    }
                    .buttonStyle(FunButtonStyle())
                    .disabled(picked.isEmpty)
                    .padding(16)
                }
            }
        }
        .tint(Theme.primary)
    }
}

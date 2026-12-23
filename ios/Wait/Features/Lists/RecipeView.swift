import SwiftUI

/// 🍳 A recipe (59.3): ingredients and steps inside one thing. Added by name like anything
/// else; open it to add ingredients and steps (paste a block and each line becomes one).
struct RecipeView: View {
    let entryId: String
    let looksOnly: Bool
    /// Just added (61.1): it opened by itself, so it says so.
    var justAdded = false
    /// Opens the full editor.
    let onEdit: () -> Void

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var newIngredient = ""
    @State private var newStep = ""
    @State private var picking = false
    /// The chip that's open (61.2): time, servings or link.
    @State private var chip: Chip?
    @State private var linkText = ""
    @FocusState private var typingIngredient: Bool

    private enum Chip { case time, serves, link }

    /// Picture and chat go through the AI: only with it on.
    private var aiOn: Bool { AIConsent.given && SyncService.shared.config != nil }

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
                    if justAdded {
                        Text("🍳 Just added to \(listName(entry))")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    chips(entry)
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

            if let chip, !looksOnly {
                Section { chipPicker(chip, entry) }
            }

            // 61.1: a new one asks how to fill it in. Type is always there; picture and
            // chat only with AI on.
            if ingredients.isEmpty && steps.isEmpty && !looksOnly {
                Section {
                    fillRow("✏️", "Type or paste", "Each line becomes one ingredient") { typingIngredient = true }
                    if aiOn {
                        fillRow("📷", "Take a picture", "A recipe card, a cookbook page or a screenshot") { handOff(entry, start: .camera) }
                        fillRow("💬", "Tell wait. in the chat", "The chat opens already on \(entry.text)") { handOff(entry, start: .typing) }
                    }
                } header: {
                    Text("How do you want to fill it in?")
                }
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
                        .focused($typingIngredient)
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

    private func listName(_ entry: ListEntry) -> String {
        store.lists.first { $0.id == entry.listId }?.name ?? "the list"
    }

    /// ⏱ 3 hr · 🍽 Serves 6 · 🔗 Link (61.2): tap one to set it right here.
    private func chips(_ entry: ListEntry) -> some View {
        let time = entry.minutes.map { "⏱ \(Recipes.time($0))" } ?? "⏱ How long?"
        let serves = entry.serves.map { "🍽 Serves \($0)" } ?? "🍽 Serves?"
        let link = ListItems.host(entry.link).map { "🔗 \($0)" } ?? "🔗 Link"
        return FlowLayout(spacing: 6) {
            chipButton(time, .time)
            chipButton(serves, .serves)
            chipButton(link, .link)
        }
    }

    private func chipButton(_ text: String, _ which: Chip) -> some View {
        Button {
            withAnimation { chip = chip == which ? nil : which }
            if which == .link { linkText = store.entries.first { $0.id == entryId }?.link ?? "" }
            Haptics.tap()
        } label: {
            Text(text)
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Theme.surfaceSecondary, in: Capsule())
                .overlay(Capsule().strokeBorder(chip == which ? Theme.primary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .disabled(looksOnly)
    }

    @ViewBuilder
    private func chipPicker(_ which: Chip, _ entry: ListEntry) -> some View {
        switch which {
        case .time:
            VStack(alignment: .leading, spacing: 8) {
                Text("⏱ How long?").font(.subheadline.weight(.bold))
                FlowLayout(spacing: 6) {
                    ForEach([30, 60, 120, 180], id: \.self) { minutes in
                        pick(Recipes.time(minutes), on: entry.minutes == minutes) { set(entry) { $0.minutes = minutes } }
                    }
                }
                Stepper(value: Binding(get: { entry.minutes ?? 0 },
                                       set: { value in set(entry, close: false) { $0.minutes = value > 0 ? value : nil } }),
                        in: 0...(48 * 60), step: 15) {
                    Text(entry.minutes.map { "Other: \(Recipes.time($0))" } ?? "Other").font(.subheadline)
                }
            }
        case .serves:
            VStack(alignment: .leading, spacing: 8) {
                Text("🍽 How many does it serve?").font(.subheadline.weight(.bold))
                FlowLayout(spacing: 6) {
                    ForEach([2, 4, 6, 8], id: \.self) { count in
                        pick("\(count)", on: entry.serves == count) { set(entry) { $0.serves = count } }
                    }
                }
                Stepper(value: Binding(get: { entry.serves ?? 0 },
                                       set: { value in set(entry, close: false) { $0.serves = value > 0 ? value : nil } }),
                        in: 0...100) {
                    Text(entry.serves.map { "Other: \($0)" } ?? "Other").font(.subheadline)
                }
            }
        case .link:
            HStack {
                TextField("Paste a link", text: $linkText)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { saveLink(entry) }
                Button("Save") { saveLink(entry) }
                    .fontWeight(.bold)
            }
        }
    }

    private func pick(_ text: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                .background(on ? AnyShapeStyle(Theme.primary) : AnyShapeStyle(Theme.surfaceSecondary), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func set(_ entry: ListEntry, close: Bool = true, _ change: (inout ListEntry) -> Void) {
        var changed = entry
        change(&changed)
        store.update(changed)
        Haptics.tap()
        if close { withAnimation { chip = nil } }
    }

    private func saveLink(_ entry: ListEntry) {
        let typed = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        set(entry) { $0.link = typed.isEmpty ? nil : typed }
    }

    private func fillRow(_ emoji: String, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(emoji).font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.bold)).foregroundStyle(Theme.text)
                    Text(detail).font(.caption).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
            }
        }
        .buttonStyle(.plain)
    }

    /// 61.3: off to the chat, already looking at this recipe.
    private func handOff(_ entry: ListEntry, start: CaptureView.Start) {
        let screen = ChatScreen.entry(id: entry.id, listId: entry.listId, name: entry.text, listName: listName(entry))
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            AppRouter.shared.capture = CaptureRequest(start: start, screen: screen)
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

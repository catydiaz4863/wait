import SwiftUI

/// 🍳 A recipe (59.3): ingredients and steps inside one thing. Added by name like anything
/// else; open it to add ingredients and steps (paste a block and each line becomes one).
struct RecipeView: View {
    let entryId: String
    let looksOnly: Bool
    /// Just added (61.1): it opened by itself, so it says so.
    var justAdded = false

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var newIngredient = ""
    @State private var newStep = ""
    @State private var picking = false
    /// The chip that's open (61.2): time, servings or link.
    @State private var chip: Chip?
    @State private var linkText = ""
    @FocusState private var typingIngredient: Bool
    /// Steps I've tapped done while cooking (62.2): they fade. Gone when it closes.
    @State private var doneSteps: Set<Int> = []
    /// Edit (63.3): the same page, editable. Nothing changes until Save.
    @State private var draft: Draft?

    private struct Draft {
        var name: String
        var note: String
        var ingredients: [String]
        var steps: [String]
    }

    private enum Chip { case time, serves, link }

    /// Picture and chat go through the AI: only with it on.
    private var aiOn: Bool { AIConsent.given && SyncService.shared.config != nil }

    var body: some View {
        NavigationStack {
            if let entry = store.entries.first(where: { $0.id == entryId }) {
                if draft != nil {
                    editing(entry)
                } else {
                    content(entry)
                }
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
                    ingredientRow(line)
                        .listRowSeparator(.hidden)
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
                let current = steps.indices.first { !doneSteps.contains($0) }
                ForEach(Array(steps.enumerated()), id: \.offset) { index, line in
                    stepRow(index, line, ingredients: ingredients, now: index == current)
                        .listRowSeparator(.hidden)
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
                Text(steps.isEmpty ? "Steps · 0" : "Steps · \(steps.count) · tap a step when it's done")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !looksOnly {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Edit") {
                        withAnimation {
                            draft = Draft(name: entry.text, note: entry.note ?? "",
                                          ingredients: entry.ingredients ?? [], steps: entry.steps ?? [])
                        }
                    }
                }
            }
            if aiOn && !looksOnly {
                // 62.4: "make it in English", "double it", "sin cilantro".
                ToolbarItem(placement: .topBarTrailing) {
                    Button { handOff(entry, start: .typing) } label: {
                        Image(systemName: "bubble.left.and.text.bubble.right")
                    }
                    .accessibilityLabel("Ask wait. about this recipe")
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

    /// 63.3: Edit turns this same page editable: fix a line, ⊖ to remove, ≡ to move.
    private func editing(_ entry: ListEntry) -> some View {
        List {
            Section {
                TextField("Name", text: draftBinding(\.name))
                    .font(.title3.weight(.bold))
                TextField("Note (optional)", text: draftBinding(\.note), axis: .vertical)
            }
            Section {
                ForEach(Array((draft?.ingredients ?? []).indices), id: \.self) { index in
                    TextField("Ingredient", text: lineBinding(\.ingredients, index), axis: .vertical)
                }
                .onDelete { draft?.ingredients.remove(atOffsets: $0) }
                .onMove { draft?.ingredients.move(fromOffsets: $0, toOffset: $1) }
                TextField("+ Ingredient (or paste a bunch)", text: $newIngredient, axis: .vertical)
                    .onSubmit { addToDraft(steps: false) }
                    .onChange(of: newIngredient) { _, text in
                        if text.contains("\n") { addToDraft(steps: false) }
                    }
            } header: {
                Text("Ingredients · \(draft?.ingredients.count ?? 0)")
            }
            Section {
                ForEach(Array((draft?.steps ?? []).indices), id: \.self) { index in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(index + 1)")
                            .font(.body.weight(.heavy))
                            .foregroundStyle(Theme.primary)
                        TextField("Step", text: lineBinding(\.steps, index), axis: .vertical)
                    }
                }
                .onDelete { draft?.steps.remove(atOffsets: $0) }
                .onMove { draft?.steps.move(fromOffsets: $0, toOffset: $1) }
                TextField("+ Step (or paste them all)", text: $newStep, axis: .vertical)
                    .onSubmit { addToDraft(steps: true) }
                    .onChange(of: newStep) { _, text in
                        if text.contains("\n") { addToDraft(steps: true) }
                    }
            } header: {
                Text("Steps · \(draft?.steps.count ?? 0)")
            }
            Section {
                Button("Delete recipe", role: .destructive) {
                    store.delete(entry)
                    Haptics.tap()
                    dismiss()
                }
            }
        }
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("Edit")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { withAnimation { draft = nil } }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(entry) }
                    .fontWeight(.bold)
                    .disabled((draft?.name ?? "").trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func draftBinding(_ path: WritableKeyPath<Draft, String>) -> Binding<String> {
        Binding(get: { draft?[keyPath: path] ?? "" }, set: { draft?[keyPath: path] = $0 })
    }

    private func lineBinding(_ path: WritableKeyPath<Draft, [String]>, _ index: Int) -> Binding<String> {
        Binding(
            get: { draft.map { $0[keyPath: path] }.flatMap { $0.indices.contains(index) ? $0[index] : nil } ?? "" },
            set: { value in
                guard let lines = draft?[keyPath: path], lines.indices.contains(index) else { return }
                // Return inside a line just ends it.
                draft?[keyPath: path][index] = value.replacingOccurrences(of: "\n", with: " ")
            })
    }

    private func addToDraft(steps: Bool) {
        let lines = Recipes.lines(steps ? newStep : newIngredient, numbered: steps)
        if steps { newStep = "" } else { newIngredient = "" }
        guard !lines.isEmpty else { return }
        if steps { draft?.steps.append(contentsOf: lines) } else { draft?.ingredients.append(contentsOf: lines) }
        Haptics.tap()
    }

    private func save(_ entry: ListEntry) {
        guard let draft else { return }
        // A line still in the + box counts.
        var ingredients = draft.ingredients + Recipes.lines(newIngredient)
        var steps = draft.steps + Recipes.lines(newStep, numbered: true)
        ingredients = ingredients.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        steps = steps.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var changed = entry
        changed.text = draft.name.trimmingCharacters(in: .whitespaces)
        let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        changed.note = note.isEmpty ? nil : note
        changed.ingredients = ingredients.isEmpty ? nil : ingredients
        changed.steps = steps.isEmpty ? nil : steps
        store.update(changed)
        newIngredient = ""
        newStep = ""
        doneSteps = []
        Haptics.success()
        withAnimation { self.draft = nil }
    }

    /// 62.1: how much on the side, in my color, so the names line up.
    private func ingredientRow(_ line: String) -> some View {
        let split = Recipes.split(line)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(split.amount ?? "")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Theme.primary)
                .multilineTextAlignment(.trailing)
                .frame(width: 76, alignment: .trailing)
            Text(split.name)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    /// Soft pill colors, from the theme, one after another.
    private static var pillColors: [Color] { [
        Theme.primarySoft, Theme.complementarySoft, Theme.success.opacity(0.28),
        Theme.warning.opacity(0.28), Theme.tentative.opacity(0.35),
    ] }

    /// 62.2: done steps fade, the one I'm on stands out with what goes in, the rest stay quiet.
    private func stepRow(_ index: Int, _ line: String, ingredients: [String], now: Bool) -> some View {
        let done = doneSteps.contains(index)
        let pills = now ? Recipes.used(in: line, ingredients: ingredients) : []
        return HStack(alignment: .top, spacing: 12) {
            Text("\(index + 1)")
                .font((now ? Font.title3 : .body).weight(.heavy))
                .foregroundStyle(Theme.primary)
                .frame(minWidth: 18, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                Text(line)
                    .font(now ? .title3 : .body)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                if !pills.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(Array(pills.enumerated()), id: \.offset) { number, pill in
                            Text(pill)
                                .font(.caption.weight(.heavy))
                                .foregroundStyle(Theme.text)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Self.pillColors[number % Self.pillColors.count], in: Capsule())
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // 63.2: a circle like a to-do, so it's clear what to tap. The words work too.
            ZStack {
                Circle().strokeBorder(Theme.primary, lineWidth: 2)
                if done {
                    Circle().fill(Theme.primary)
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Theme.onPrimary)
                }
            }
            .frame(width: 26, height: 26)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            // 63.1: the whole step is the button.
            withAnimation(.easeOut(duration: 0.25)) {
                if done { doneSteps.remove(index) } else { doneSteps.insert(index) }
            }
            Haptics.tap()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Step \(index + 1): \(line)")
        .accessibilityValue(done ? "Done" : "")
        .accessibilityHint(done ? "Tap to undo" : "Tap when it's done")
        .padding(now ? 10 : 0)
        .background {
            if now {
                RoundedRectangle(cornerRadius: 14).fill(Theme.surfaceSecondary)
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.primary, lineWidth: 2))
            }
        }
        .opacity(done ? 0.4 : 1)
        .padding(.vertical, 2)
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

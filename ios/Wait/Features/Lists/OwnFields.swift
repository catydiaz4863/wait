import SwiftUI

/// One own field to fill in (53.3, 53.4): in the add box (boxed) or tapping a thing.
/// An empty value means nothing was filled in; every field is skippable.
struct OwnFieldInput: View {
    let field: OwnField
    @Binding var value: String
    var boxed = true

    var body: some View {
        content
            .modifier(OwnFieldBox(on: boxed))
    }

    @ViewBuilder private var content: some View {
        switch field.kind {
        case .text:
            HStack(spacing: 8) {
                label
                TextField(field.name, text: $value)
                    .font(.subheadline)
            }
        case .number:
            HStack(spacing: 8) {
                label
                Spacer(minLength: 4)
                stepButton("minus") { step(-1) }
                TextField("0", text: $value)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .font(.subheadline.weight(.bold))
                    .frame(width: 64)
                stepButton("plus") { step(1) }
            }
        case .money:
            HStack(spacing: 8) {
                label
                Spacer(minLength: 4)
                Text("$").foregroundStyle(Theme.secondaryText)
                TextField("0.00", text: $value)
                    .keyboardType(.decimalPad)
                    .font(.subheadline.weight(.bold))
                    .frame(width: 90)
            }
        case .yesNo:
            Toggle(isOn: Binding(get: { value == OwnField.yes }, set: { value = $0 ? OwnField.yes : "" })) {
                label
            }
        case .pickOne:
            VStack(alignment: .leading, spacing: 6) {
                label
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(field.choices, id: \.self) { choice in
                            let on = value == choice
                            Button {
                                value = on ? "" : choice
                                Haptics.tap()
                            } label: {
                                Text(choice)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(on ? Theme.primary : Theme.surface, in: Capsule())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
            }
        case .date:
            HStack(spacing: 8) {
                label
                Spacer(minLength: 4)
                if let day = OwnField.day(value) {
                    DatePicker(field.name, selection: Binding(get: { day }, set: { value = OwnField.day($0) }),
                               displayedComponents: .date)
                        .labelsHidden()
                    Button {
                        value = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("No date")
                } else {
                    Button("Add a date") { value = OwnField.day(Date()) }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                }
            }
        }
    }

    private var label: some View {
        Text(field.label)
            .font(boxed ? .caption.weight(.bold) : .body)
            .foregroundStyle(boxed ? Theme.secondaryText : Theme.text)
            .frame(minWidth: boxed ? 78 : nil, alignment: .leading)
    }

    private func stepButton(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
                .frame(width: 28, height: 28)
                .background(Theme.surface, in: Circle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(icon == "plus" ? "More" : "Less")
    }

    private func step(_ by: Int) {
        let now = Int(value.trimmingCharacters(in: .whitespaces)) ?? 0
        let next = max(now + by, 0)
        value = next == 0 ? "" : String(next)
        Haptics.tap()
    }
}

private struct OwnFieldBox: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on {
            content
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            content
        }
    }
}

/// ＋ Make your own (53.1–53.3): name it, and it's a text box. What goes in it is
/// optional: Number, Money, Yes / No, Pick one (choices typed once), Date, or your own
/// rating (⭐🔥❤️😂💲 or 1–10).
struct MakeOwnFieldSheet: View {
    /// What was made: a field, or a rating.
    enum Made {
        case field(OwnField)
        case rating(RatingScale)
    }

    /// Ratings are up to 3 a list.
    var canRate = true
    let onAdd: (Made) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var kind: OwnField.Kind = .text
    @State private var rating = false
    @State private var look = RatingScale.Look.own[0]
    @State private var choices: [String] = []
    @State private var choice = ""
    @FocusState private var focus: Focus?

    private enum Focus { case name, choice }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canAdd: Bool { !trimmed.isEmpty && (rating || kind != .pickOne || !pendingChoices.isEmpty) }
    /// The choices, with one still being typed.
    private var pendingChoices: [String] {
        let typed = choice.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty || choices.contains(typed) ? choices : choices + [typed]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Name it", text: $name)
                        .font(.title3.weight(.bold))
                        .focused($focus, equals: .name)
                        .submitLabel(.done)
                        .padding(12)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    header("What goes in it? · optional")
                    FlowLayout(spacing: 7) {
                        ForEach(OwnField.Kind.allCases) { option in
                            chip(option.chip, on: !rating && kind == option) {
                                rating = false
                                kind = option
                                if option == .pickOne { focus = .choice }
                            }
                        }
                        if canRate {
                            chip("⭐ Rating", on: rating) { rating = true }
                        }
                    }

                    if rating {
                        header("Your own rating uses")
                        FlowLayout(spacing: 7) {
                            ForEach(RatingScale.Look.own) { option in
                                chip(option.chip, on: look == option) { look = option }
                                    .accessibilityLabel(option.title)
                            }
                        }
                    } else if kind == .pickOne {
                        header("Choices")
                        FlowLayout(spacing: 7) {
                            ForEach(choices, id: \.self) { option in
                                chip("\(option) ✕", on: false) { choices.removeAll { $0 == option } }
                                    .accessibilityLabel("Remove \(option)")
                            }
                        }
                        HStack(spacing: 8) {
                            Image(systemName: "plus")
                                .foregroundStyle(Theme.secondaryText)
                            TextField("Add a choice", text: $choice)
                                .focused($focus, equals: .choice)
                                .submitLabel(.next)
                                .onSubmit { addChoice() }
                        }
                        .padding(12)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Text(hint)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle("Make your own")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }
                        .fontWeight(.bold)
                        .disabled(!canAdd)
                }
            }
            .onAppear { focus = .name }
        }
        .tint(Theme.primary)
        .presentationDetents([.medium, .large])
    }

    private var hint: String {
        if rating { return "Everyone rates on their own, like the other ratings." }
        switch kind {
        case .text: return "Text unless you pick something else."
        case .pickOne: return "Then it's one tap per thing, and the choices become filters."
        case .yesNo: return "A switch on each thing, and a filter chip."
        default: return "Every field is skippable. Only the name is needed."
        }
    }

    private func addChoice() {
        let typed = choice.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty, !choices.contains(typed) { choices.append(typed) }
        choice = ""
        focus = .choice
    }

    private func add() {
        guard canAdd else { return }
        if rating {
            onAdd(.rating(RatingScale(name: trimmed, style: look.style, emoji: look.emoji)))
        } else {
            onAdd(.field(OwnField(name: trimmed, kind: kind, choices: kind == .pickOne ? pendingChoices : [])))
        }
        Haptics.success()
        dismiss()
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            Haptics.tap()
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(on ? Theme.primary : Theme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func header(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.secondaryText)
            .padding(.top, 2)
    }
}

/// Change a field later (53.6, owner only): rename it, reorder or add choices, or remove
/// it. Things keep what was typed: removing hides it, adding it back brings it back.
struct OwnFieldEditor: View {
    let onSave: (OwnField) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var field: OwnField
    @State private var choice = ""

    init(field: OwnField, onSave: @escaping (OwnField) -> Void) {
        self.onSave = onSave
        _field = State(initialValue: field)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Name") {
                        TextField("Name", text: $field.name)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Kind", value: field.kind.chip)
                }
                if field.kind == .pickOne {
                    Section {
                        ForEach(field.choices, id: \.self) { option in
                            Text(option)
                        }
                        .onMove { field.choices.move(fromOffsets: $0, toOffset: $1) }
                        .onDelete { field.choices.remove(atOffsets: $0) }
                        HStack {
                            Image(systemName: "plus").foregroundStyle(Theme.primary)
                            TextField("Add a choice", text: $choice)
                                .submitLabel(.done)
                                .onSubmit { addChoice() }
                        }
                    } header: {
                        Text("Choices")
                    } footer: {
                        Text("Hold and drag to reorder. Swipe to remove one; things that had it keep it.")
                    }
                }
                Section {
                    Button("Remove this field", role: .destructive) {
                        field.removed = true
                        onSave(field)
                        dismiss()
                    }
                } footer: {
                    Text("Rename, reorder or remove anytime. Things keep what you typed: removing hides it, and adding it back brings it back.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(field.name.isEmpty ? "Field" : field.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        addChoice()
                        field.name = field.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(field)
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(field.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .tint(Theme.primary)
    }

    private func addChoice() {
        let typed = choice.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty, !field.choices.contains(typed) { field.choices.append(typed) }
        choice = ""
    }
}

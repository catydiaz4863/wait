import SwiftUI

/// 🪜 Stages (55.1, 55.2, owner only): pick a ready set or make your own, then rename,
/// reorder, give each a color and emoji, and say how its things show: Show, Fold or Hide.
/// A stage can be just a name, just an emoji, or both, never blank. Things keep their stage
/// when it's renamed.
struct StagesView: View {
    let onSave: ([ListStage]?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var stages: [ListStage]
    @State private var newStage = ""
    /// The stage whose color and emoji are open.
    @State private var styling: String?

    init(stages: [ListStage]?, onSave: @escaping ([ListStage]?) -> Void) {
        self.onSave = onSave
        _stages = State(initialValue: stages ?? [])
    }

    var body: some View {
        NavigationStack {
            Group {
                if stages.isEmpty {
                    picker
                } else {
                    editor
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Stages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if !stages.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save() }
                            .fontWeight(.bold)
                            .disabled(!canSave)
                    }
                }
            }
        }
        .tint(Theme.primary)
    }

    /// 55.1: a ready set is only a starting point.
    private var picker: some View {
        List {
            Section {
                ForEach(StageSet.ready) { set in
                    Button {
                        stages = set.fresh()
                        Haptics.tap()
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("\(set.emoji) \(set.name)").font(.body.weight(.bold)).foregroundStyle(Theme.text)
                            flow(set.stages)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Theme.surface)
                }
                Button {
                    stages = StageSet.own
                    Haptics.tap()
                } label: {
                    Label("Make your own stages", systemImage: "plus")
                        .font(.body.weight(.semibold))
                }
                .listRowBackground(Theme.surface)
            } footer: {
                Text("A ready set is only a starting point: every name can be changed next. Stages are the same for everyone on the list.")
            }
        }
    }

    /// "Want to read → Reading → Read · Didn't finish".
    private func flow(_ stages: [ListStage]) -> some View {
        FlowLayout(spacing: 4) {
            ForEach(Array(stages.enumerated()), id: \.element.id) { index, stage in
                let color = ListStages.color(stage, in: stages)
                HStack(spacing: 4) {
                    if index > 0 {
                        Text(stage.finished && stages[index - 1].finished ? "·" : "→")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Text(stage.label)
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(color)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(color.opacity(0.18), in: Capsule())
                }
            }
        }
    }

    /// 55.2: rename, reorder, color and emoji, Show / Fold / Hide.
    private var editor: some View {
        List {
            Section {
                ForEach($stages) { $stage in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            let color = ListStages.color(stage, in: stages)
                            Button {
                                withAnimation { styling = styling == stage.id ? nil : stage.id }
                                Haptics.tap()
                            } label: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(color.opacity(0.22))
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(color, lineWidth: 2)
                                    if let emoji = stage.emoji {
                                        Text(emoji).font(.system(size: 20))
                                    } else {
                                        Circle().fill(color).frame(width: 12, height: 12)
                                    }
                                }
                                .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Color and emoji for \(stage.label.isEmpty ? "this stage" : stage.label)")
                            TextField(stage.emoji == nil ? "Name" : "Name (optional)", text: $stage.name)
                                .font(.body.weight(.semibold))
                        }
                        if stage.isBlank {
                            Text("Add a name or an emoji. A stage can't be blank.")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.red)
                        }
                        if styling == stage.id {
                            looks($stage)
                        }
                        Picker("Shows", selection: $stage.look) {
                            ForEach(ListStage.Look.allCases, id: \.self) { look in
                                Text(look.label).tag(look)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Theme.surface)
                }
                .onMove { stages.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { stages.remove(atOffsets: $0) }
                HStack {
                    Image(systemName: "plus").foregroundStyle(Theme.primary)
                    TextField("Add a stage", text: $newStage)
                        .submitLabel(.done)
                        .onSubmit(addStage)
                }
                .listRowBackground(Theme.surface)
            } footer: {
                Text("Show: a normal section. Fold: tucked at the bottom, one tap to open. Hide: off the list, only search or the small hidden line finds them. Tap the square for a color and emoji. Hold and drag to reorder, swipe to remove.")
            }
            Section {
                Button("Turn off stages", role: .destructive) {
                    onSave(nil)
                    dismiss()
                }
                .listRowBackground(Theme.surface)
            } footer: {
                Text("Things stay on the list, done or not.")
            }
        }
    }

    /// A stage's color and emoji: 8 colors, quick emoji, or type any.
    private func looks(_ stage: Binding<ListStage>) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 8)
        let current = stage.wrappedValue
        let shown = ListStages.color(current, in: stages)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Color").font(.caption.weight(.bold)).foregroundStyle(Theme.secondaryText)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(ListStages.palette, id: \.hex) { swatch in
                    let on = current.color == swatch.hex
                    Button {
                        stage.wrappedValue.color = swatch.hex
                        Haptics.tap()
                    } label: {
                        Circle()
                            .fill(Color(hex: ListStages.hexValue(swatch.hex) ?? 0))
                            .overlay(Circle().strokeBorder(Theme.text, lineWidth: on ? 3 : 0))
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(swatch.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Text("Emoji").font(.caption.weight(.bold)).foregroundStyle(Theme.secondaryText)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(ListStages.emojis, id: \.self) { emoji in
                    let on = current.emoji == emoji
                    Button {
                        stage.wrappedValue.emoji = emoji
                        Haptics.tap()
                    } label: {
                        Text(emoji)
                            .font(.system(size: 18))
                            .frame(width: 34, height: 34)
                            .background(on ? shown.opacity(0.35) : Theme.background,
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            HStack(spacing: 10) {
                TextField("Or type any emoji", text: Binding(
                    get: { "" },
                    set: { typed in
                        if let emoji = Self.lastEmoji(typed) { stage.wrappedValue.emoji = emoji }
                    }))
                    .font(.subheadline)
                Button(current.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                       ? "Add a name first" : "No emoji") {
                    stage.wrappedValue.emoji = nil
                    Haptics.tap()
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .disabled(current.emoji == nil || current.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(10)
        .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// The last emoji typed, if any: "a😀" → "😀", "hi" → nil.
    static func lastEmoji(_ typed: String) -> String? {
        guard let last = typed.last, let first = last.unicodeScalars.first, first.properties.isEmoji,
              first.properties.isEmojiPresentation || last.unicodeScalars.count > 1 else { return nil }
        return String(last)
    }

    /// Every stage has a name or an emoji, and there are at least two.
    private var canSave: Bool {
        !stages.contains(where: \.isBlank) && stages.count >= 2
    }

    private var named: [ListStage] {
        stages.map { stage in
            var named = stage
            named.name = stage.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return named
        }.filter { !$0.isBlank }
    }

    private func addStage() {
        let typed = newStage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        // A new one goes just before the folded and hidden ones.
        let at = stages.firstIndex(where: { $0.look != .show }) ?? stages.count
        stages.insert(ListStage(name: typed, shows: .show), at: at)
        newStage = ""
    }

    private func save() {
        addStage()
        let kept = named
        onSave(kept.count >= 2 ? kept : nil)
        Haptics.success()
        dismiss()
    }
}

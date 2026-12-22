import SwiftUI

/// 🪜 Stages (55.1, 55.2, owner only): pick a ready set or make your own, then rename,
/// reorder and mark which ones mean 🏁 finished. Things keep their stage when renamed.
struct StagesView: View {
    let onSave: ([ListStage]?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var stages: [ListStage]
    @State private var newStage = ""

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
                            .disabled(named.count < 2)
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
                    Text(stage.name)
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(color)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(color.opacity(0.18), in: Capsule())
                }
            }
        }
    }

    /// 55.2: rename, reorder, 🏁 finished.
    private var editor: some View {
        List {
            Section {
                ForEach($stages) { $stage in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(ListStages.color(stage, in: stages))
                            .frame(width: 10, height: 10)
                        TextField("Stage name", text: $stage.name)
                            .font(.body.weight(.semibold))
                        Button {
                            stage.finished.toggle()
                            Haptics.tap()
                        } label: {
                            Text(stage.finished ? "🏁 finished" : "🏁")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(stage.finished ? Theme.text : Theme.secondaryText)
                                .opacity(stage.finished ? 1 : 0.5)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(stage.finished ? "Finished. Tap to make it a stage along the way" : "Mark as finished")
                    }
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
                Text("Tap 🏁 to mark the ones that mean finished: they fold to the bottom. Hold and drag to reorder, swipe to remove. Things keep their stage when you rename it.")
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

    private var named: [ListStage] {
        stages.map { stage in
            var named = stage
            named.name = stage.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return named
        }.filter { !$0.name.isEmpty }
    }

    private func addStage() {
        let typed = newStage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return }
        // A new one goes just before the finished ones.
        let at = stages.firstIndex(where: \.finished) ?? stages.count
        stages.insert(ListStage(name: typed), at: at)
        newStage = ""
    }

    private func save() {
        addStage()
        var kept = named
        // At least one way to finish, so checking things off still works.
        if !kept.contains(where: \.finished), let last = kept.indices.last { kept[last].finished = true }
        onSave(kept.count >= 2 ? kept : nil)
        Haptics.success()
        dismiss()
    }
}

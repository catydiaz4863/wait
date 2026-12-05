import SwiftUI

/// "Tell me anything…": I dump it, wait. adds new things and changes the ones I
/// already have ("brunch moved to sunday"), saves it all, and shows what it did
/// with an Undo.
struct CaptureView: View {
    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    @State private var text = ""
    @State private var keepPrivate = false
    @State private var phase: Phase = .writing
    @State private var editorTarget: ItemEditorView.Target?

    private enum Phase {
        case writing
        case reading
        case done(CaptureResult)
        case failed(String)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var aiAvailable: Bool { sync.config != nil && !keepPrivate }

    var body: some View {
        NavigationStack {
            Form {
                switch phase {
                case .writing, .reading:
                    writingSections
                case .done(let result):
                    doneSections(result)
                case .failed(let message):
                    failedSections(message)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Tell me anything")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .onAppear { focused = true }
        }
        .tint(Theme.accent)
        .interactiveDismissDisabled(isReading)
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
    }

    // MARK: - Writing

    @ViewBuilder
    private var writingSections: some View {
        Section {
            TextField("New stuff, or changes: \u{201C}brunch moved to sunday\u{201D}… Spanglish welcome", text: $text, axis: .vertical)
                .lineLimit(4...12)
                .focused($focused)
                .disabled(isReading)
        } footer: {
            if aiAvailable {
                Text("wait. adds new things and updates the ones you already have. You can undo.")
            } else if sync.config == nil {
                Text("Connect your backend in Settings to have wait. sort it for you. For now you'll fill in the details.")
            } else {
                Text("Stays on your phone. You'll fill in the details.")
            }
        }

        Section {
            Toggle(isOn: $keepPrivate) {
                Label("Don't send to AI", systemImage: "lock")
            }
            .disabled(isReading)
            if !keepPrivate && sync.config != nil && SensitiveCheck.looksSensitive(text) {
                Label {
                    Text("This looks private (health, IDs or banking). It would be sent to Claude to understand it. Turn on \u{201C}Don't send to AI\u{201D} to keep it on your phone.")
                        .font(.footnote)
                } icon: {
                    Image(systemName: "exclamationmark.shield")
                        .foregroundStyle(Theme.accent)
                }
            }
        }
    }

    // MARK: - After

    @ViewBuilder
    private func doneSections(_ result: CaptureResult) -> some View {
        if result.isEmpty {
            Section {
                Text(result.question ?? "I didn't catch anything to add or change.")
                Button("Add it myself") { editorTarget = .newWithText(trimmed, keepPrivate: false) }
            }
        } else {
            if let summary = result.summary {
                Section {
                    Text(summary)
                        .font(.body.weight(.medium))
                }
            }

            if !result.created.isEmpty {
                Section {
                    ForEach(result.created) { item in
                        editableRow(item) { CapturedRow(item: $0) }
                    }
                } header: {
                    Text(result.created.count == 1 ? "Added 1 thing ✨" : "Added \(result.created.count) things ✨")
                }
            }

            let updated = result.changes.filter { $0.kind == .edited || $0.kind == .rescheduled }
            if !updated.isEmpty {
                Section("Changed") {
                    ForEach(updated) { change in
                        editableRow(change.after) { ChangedRow(change: change, current: $0) }
                    }
                }
            }

            let finished = result.changes.filter { $0.kind == .completed || $0.kind == .dropped }
            if !finished.isEmpty {
                Section("Done & dropped") {
                    ForEach(finished) { change in
                        Label {
                            Text(change.before.title)
                                .strikethrough()
                                .foregroundStyle(Theme.secondaryText)
                        } icon: {
                            Image(systemName: change.kind == .completed ? "checkmark.circle.fill" : "xmark.circle")
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
            }

            if let question = result.question {
                Section("wait. asks") {
                    Text(question)
                }
            }

            Section {
                Button("Undo all of it", role: .destructive) {
                    store.undoCapture(result)
                    Haptics.light()
                    phase = .writing
                }
            } footer: {
                Text("Tap something to fix it.")
            }
        }
    }

    /// A row that opens the editor with the item as it is now.
    private func editableRow<Row: View>(_ item: Item, @ViewBuilder row: @escaping (Item) -> Row) -> some View {
        let current = store.items.first { $0.id == item.id } ?? item
        return Button {
            editorTarget = .edit(current)
        } label: {
            row(current)
        }
        .foregroundStyle(Theme.text)
    }

    @ViewBuilder
    private func failedSections(_ message: String) -> some View {
        Section {
            Text(message)
            Button("Try again") { Task { await submit() } }
            Button("Add it myself") { editorTarget = .newWithText(trimmed, keepPrivate: keepPrivate) }
        }
    }

    // MARK: - Toolbar & actions

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if case .done = phase {
                EmptyView()
            } else {
                Button("Cancel") { dismiss() }
                    .disabled(isReading)
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            switch phase {
            case .done:
                Button("Done") { dismiss() }
            case .reading:
                ProgressView()
            default:
                Button(aiAvailable ? "Add" : "Next") { Task { await submit() } }
                    .disabled(trimmed.isEmpty)
            }
        }
    }

    private var isReading: Bool {
        if case .reading = phase { return true }
        return false
    }

    private func submit() async {
        guard !trimmed.isEmpty else { return }
        guard aiAvailable else {
            editorTarget = .newWithText(trimmed, keepPrivate: keepPrivate)
            return
        }

        phase = .reading
        focused = false
        let context = CaptureMapper.context(from: store.items, calendar: .current)
        do {
            let plan = try await CaptureService.plan(trimmed, context: context)
            // My items may have changed while wait. was thinking: change the latest versions.
            let latest = context.compactMapValues { old in store.items.first { $0.id == old.id } }
            let result = CaptureMapper.result(of: plan, context: latest, now: Date(), calendar: .current)
            store.applyCapture(result)
            if !result.isEmpty { Haptics.success() }
            phase = .done(result)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

/// What wait. understood, in one glance.
private struct CapturedRow: View {
    let item: Item

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.body.weight(.semibold))
                if let meta = ItemFormat.meta(for: item, now: Date(), showsDay: true) {
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private var icon: String {
        switch item.kind {
        case .plan: return item.firmness == .locked ? "lock.fill" : "calendar"
        case .task: return "checkmark.circle"
        case .loop: return "hourglass"
        case .money: return "dollarsign.circle"
        case .recurring: return "arrow.triangle.2.circlepath"
        }
    }
}

/// An item wait. changed: what it is now, and what it was.
private struct ChangedRow: View {
    let change: CaptureChange
    /// The item as it is now (I may have edited it since).
    let current: Item

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: change.kind == .rescheduled ? "arrow.uturn.right.circle" : "pencil.circle")
                .foregroundStyle(Theme.accent)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                Text(current.title)
                    .font(.body.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private var detail: String {
        let now = Date()
        if change.kind == .rescheduled {
            let before = ItemFormat.timeLabel(for: change.before, now: now, showsDay: true) ?? "No date"
            let after = ItemFormat.timeLabel(for: current, now: now, showsDay: true) ?? "No date"
            return "\(before) → \(after)"
        }
        if change.before.title != change.after.title {
            return "Was \u{201C}\(change.before.title)\u{201D}"
        }
        return ItemFormat.meta(for: current, now: now, showsDay: true) ?? "Updated"
    }
}

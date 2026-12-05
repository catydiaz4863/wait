import SwiftUI

/// "Tell me anything…": I dump it, wait. turns it into items, saves them, and
/// shows what it understood with an Undo.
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
        case added([Item], question: String?)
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
                case .added(let items, let question):
                    addedSections(items, question: question)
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
            TextField("Plans, to-dos, who owes who… Spanglish welcome", text: $text, axis: .vertical)
                .lineLimit(4...12)
                .focused($focused)
                .disabled(isReading)
        } footer: {
            if aiAvailable {
                Text("wait. figures out what's what, then saves it. You can undo.")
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
    private func addedSections(_ items: [Item], question: String?) -> some View {
        if items.isEmpty {
            Section {
                Text("I didn't catch anything to remember.")
                Button("Add it myself") { editorTarget = .newWithText(trimmed) }
            }
        } else {
            Section {
                ForEach(items) { item in
                    Button {
                        if let current = store.items.first(where: { $0.id == item.id }) {
                            editorTarget = .edit(current)
                        }
                    } label: {
                        CapturedRow(item: store.items.first { $0.id == item.id } ?? item)
                    }
                    .foregroundStyle(Theme.text)
                }
            } header: {
                Text(items.count == 1 ? "Added 1 thing ✨" : "Added \(items.count) things ✨")
            } footer: {
                Text("Tap one to fix it.")
            }

            if let question {
                Section("wait. asks") {
                    Text(question)
                }
            }

            Section {
                Button("Undo", role: .destructive) {
                    store.delete(items)
                    Haptics.light()
                    phase = .writing
                }
            }
        }
    }

    @ViewBuilder
    private func failedSections(_ message: String) -> some View {
        Section {
            Text(message)
            Button("Try again") { Task { await submit() } }
            Button("Add it myself") { editorTarget = .newWithText(trimmed) }
        }
    }

    // MARK: - Toolbar & actions

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if case .added = phase {
                EmptyView()
            } else {
                Button("Cancel") { dismiss() }
                    .disabled(isReading)
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            switch phase {
            case .added:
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
            editorTarget = .newWithText(trimmed)
            return
        }

        phase = .reading
        focused = false
        do {
            let result = try await CaptureService.capture(trimmed)
            store.add(result.items, detail: "ai")
            Haptics.success()
            phase = .added(result.items, question: result.question)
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

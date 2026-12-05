import SwiftUI

/// "Tell me anything…": I dump it, wait. adds new things and changes the ones I
/// already have ("brunch moved to sunday"), saves it all, and shows what it did
/// with an Undo. I can type it or say it.
struct CaptureView: View {
    /// Opened from the mic: start recording right away.
    var startsListening = false

    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    @State private var text = ""
    @State private var keepPrivate = false
    @State private var phase: Phase = .writing
    @State private var editorTarget: ItemEditorView.Target?
    @State private var recorder = VoiceRecorder()
    @State private var appeared = false

    private enum Phase {
        case writing
        /// Recording my voice.
        case listening
        /// Turning the recording into text.
        case hearing
        /// Claude is working out what to add or change.
        case reading
        case done(CaptureResult)
        case failed(String)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var aiAvailable: Bool { sync.config != nil && !keepPrivate }
    /// Voice goes through the backend, so it's off for private captures
    /// (the keyboard's own dictation mic stays on the phone).
    private var voiceAvailable: Bool { aiAvailable }

    var body: some View {
        NavigationStack {
            Form {
                switch phase {
                case .listening:
                    listeningSections
                case .writing, .hearing, .reading:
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
            .onAppear {
                guard !appeared else { return }  // only the first time, not after the editor closes
                appeared = true
                if startsListening && voiceAvailable {
                    Task { await startListening() }
                } else {
                    focused = true
                }
            }
            .onChange(of: recorder.stoppedOnItsOwn) { _, stopped in
                if stopped, case .listening = phase { Task { await finishListening() } }
            }
            .onDisappear { recorder.cancel() }
        }
        .tint(Theme.accent)
        .interactiveDismissDisabled(isBusy)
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
                .disabled(isBusy)
            if case .hearing = phase {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Writing down what you said…")
                        .foregroundStyle(Theme.secondaryText)
                }
            } else if voiceAvailable && !isBusy {
                Button {
                    Task { await startListening() }
                } label: {
                    Label(trimmed.isEmpty ? "Say it instead" : "Add more by voice", systemImage: "mic.fill")
                }
            }
            if recorder.state == .denied {
                Text("Mic access is off. Turn it on in the Settings app → wait. → Microphone.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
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
            .disabled(isBusy)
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

    // MARK: - Listening

    @ViewBuilder
    private var listeningSections: some View {
        Section {
            VStack(spacing: 18) {
                LevelMeter(level: recorder.level)
                    .frame(height: 44)
                Text(Self.clock(recorder.elapsed))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                Button {
                    Task { await finishListening() }
                } label: {
                    Label("Done talking", systemImage: "stop.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.vertical, 8)
        } header: {
            Text("Listening…")
        } footer: {
            Text("Talk like you'd text a friend, Spanglish included. New stuff or changes (\u{201C}brunch moved to sunday\u{201D}). Up to 3 minutes.")
        }
    }

    private static func clock(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds)
        return String(format: "%d:%02d", whole / 60, whole % 60)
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

            Section("You said") {
                Text(trimmed)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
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
            if !trimmed.isEmpty {
                Text(trimmed)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                Button("Try again") { Task { await submit() } }
                Button("Add it myself") { editorTarget = .newWithText(trimmed, keepPrivate: keepPrivate) }
            }
            if voiceAvailable {
                Button("Record again") { Task { await startListening() } }
            }
            Button("Type it instead") {
                phase = .writing
                focused = true
            }
        }
    }

    // MARK: - Toolbar & actions

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if case .done = phase {
                EmptyView()
            } else {
                Button("Cancel") {
                    recorder.cancel()
                    dismiss()
                }
                .disabled(isWorking)
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            switch phase {
            case .done:
                Button("Done") { dismiss() }
            case .reading, .hearing:
                ProgressView()
            case .listening:
                EmptyView()
            default:
                Button(aiAvailable ? "Add" : "Next") { Task { await submit() } }
                    .disabled(trimmed.isEmpty)
            }
        }
    }

    /// Waiting on the backend: can't cancel mid-way.
    private var isWorking: Bool {
        switch phase {
        case .reading, .hearing: return true
        default: return false
        }
    }

    /// Anything in progress, recording included: no swipe-to-dismiss.
    private var isBusy: Bool {
        if case .listening = phase { return true }
        return isWorking
    }

    private func startListening() async {
        focused = false
        if await recorder.start() {
            Haptics.light()
            phase = .listening
        } else {
            phase = .writing
        }
    }

    /// Stops recording, writes it down, and (if that's all there is) sends it right away.
    private func finishListening() async {
        guard case .listening = phase else { return }
        guard let file = recorder.stop() else {
            phase = .writing  // too short to be anything
            return
        }
        Haptics.light()
        phase = .hearing
        do {
            let heard = try await TranscribeService.transcribe(file)
            let wasEmpty = trimmed.isEmpty
            text = wasEmpty ? heard : trimmed + "\n" + heard
            if wasEmpty && !SensitiveCheck.looksSensitive(text) {
                await submit()
            } else {
                phase = .writing  // let me look first: it's private-looking, or I'm mid-edit
                focused = true
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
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

/// A row of bars that move with my voice, so I can see it's listening.
private struct LevelMeter: View {
    let level: Float
    private static let bars = 24

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(0..<Self.bars, id: \.self) { index in
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: 5, height: height(for: index))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.12), value: level)
        .accessibilityHidden(true)
    }

    /// Taller in the middle, scaled by how loud I am.
    private func height(for index: Int) -> CGFloat {
        let middle = Double(Self.bars - 1) / 2
        let shape = 1 - abs(Double(index) - middle) / middle * 0.6
        let wobble = 0.75 + 0.25 * sin(Double(index) * 1.7)
        return max(5, 44 * CGFloat(Double(level) * shape * wobble))
    }
}

import PhotosUI
import SwiftUI

/// "Tell me anything…": I dump it, wait. adds new things and changes the ones I
/// already have ("brunch moved to sunday"), saves it all, and shows what it did
/// with an Undo. I can type it, say it, or show it (flyers, screenshots).
struct CaptureView: View {
    /// How I opened it: the bar (type), the mic (record right away) or the camera button.
    enum Start { case typing, voice, photos }

    var start: Start = .typing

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
    @State private var images: [CaptureImage] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showsPhotos = false
    @State private var showsCamera = false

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
    /// Same for images: only AI can read them.
    private var imagesAvailable: Bool { aiAvailable }
    private var hasContent: Bool { !trimmed.isEmpty || !images.isEmpty }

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
                switch start {
                case .voice where voiceAvailable:
                    Task { await startListening() }
                case .photos where imagesAvailable:
                    showsPhotos = true
                default:
                    focused = true
                }
            }
            .onChange(of: pickerItems) { _, picked in
                guard !picked.isEmpty else { return }
                Task { await load(picked) }
            }
            .onChange(of: keepPrivate) { _, isPrivate in
                if isPrivate { images.removeAll() }  // photos can only be read by the AI
            }
            .photosPicker(
                isPresented: $showsPhotos, selection: $pickerItems,
                maxSelectionCount: max(1, CaptureImage.maxCount - images.count), matching: .images)
            .fullScreenCover(isPresented: $showsCamera) {
                CameraPicker { photo in
                    if let image = CaptureImage(photo) { images.append(image) }
                }
                .ignoresSafeArea()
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
            if !images.isEmpty {
                ImageStrip(images: images, removable: !isBusy) { removed in
                    images.removeAll { $0.id == removed.id }
                }
            }
            TextField(
                images.isEmpty
                    ? "Add, change or ask: \u{201C}brunch moved to sunday\u{201D}, \u{201C}am I free tonight?\u{201D}… Spanglish welcome"
                    : "Anything to add? \u{201C}remind me to buy tickets\u{201D} (optional)",
                text: $text, axis: .vertical)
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
            if imagesAvailable && !isBusy && images.count < CaptureImage.maxCount {
                Button {
                    showsPhotos = true
                } label: {
                    Label("Add a photo or screenshot", systemImage: "photo.on.rectangle")
                }
                if CameraPicker.isAvailable {
                    Button {
                        showsCamera = true
                    } label: {
                        Label("Take a photo", systemImage: "camera")
                    }
                }
            }
            if recorder.state == .denied {
                Text("Mic access is off. Turn it on in the Settings app → wait. → Microphone.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        } footer: {
            if aiAvailable && !images.isEmpty {
                Text("wait. reads the image (sent to Claude) and adds what's in it. You can undo.")
            } else if aiAvailable {
                Text("wait. adds new things, updates the ones you already have, and answers questions about your plans. You can undo.")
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
        if let answer = result.answer {
            Section {
                Text(answer)
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(result.answerItems) { item in
                    editableRow(item) { CapturedRow(item: $0) }
                }
            }
        }

        if result.isEmpty && result.answer == nil {
            Section {
                Text(result.question ?? "I didn't catch anything to add or change.")
                Button("Add it myself") { editorTarget = .newWithText(trimmed, keepPrivate: false) }
            }
        } else if !result.isEmpty {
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

            Section(images.isEmpty ? "You said" : "You shared") {
                if !images.isEmpty {
                    ImageStrip(images: images, removable: false) { _ in }
                }
                if !trimmed.isEmpty {
                    Text(trimmed)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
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

        if result.isEmpty, result.answer != nil {
            Section("You asked") {
                Text(trimmed)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                Button("Ask or add something else") {
                    text = ""
                    images.removeAll()
                    phase = .writing
                    focused = true
                }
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
            }
            if hasContent {
                Button("Try again") { Task { await submit() } }
            }
            if !trimmed.isEmpty {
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
                    .disabled(!hasContent)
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

    /// Turns picked photos into small JPEGs, up to the limit.
    private func load(_ picked: [PhotosPickerItem]) async {
        pickerItems = []
        for item in picked where images.count < CaptureImage.maxCount {
            if let data = try? await item.loadTransferable(type: Data.self), let image = CaptureImage(data: data) {
                images.append(image)
            }
        }
        if !images.isEmpty { focused = true }  // room for "remind me to buy tickets"
    }

    private func submit() async {
        guard hasContent else { return }
        guard aiAvailable else {
            editorTarget = .newWithText(trimmed, keepPrivate: keepPrivate)
            return
        }

        phase = .reading
        focused = false
        let context = CaptureMapper.context(from: store.items, calendar: .current)
        do {
            let plan = try await CaptureService.plan(trimmed, images: images.map(\.jpeg), context: context)
            // My items may have changed while wait. was thinking: change the latest versions.
            let latest = context.compactMapValues { old in store.items.first { $0.id == old.id } }
            let result = CaptureMapper.result(of: plan, context: latest, now: Date(), calendar: .current)
            store.applyCapture(result)
            if !result.isEmpty || result.answer != nil { Haptics.success() }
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
                if let extras = extras {
                    Text(extras)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
        }
    }

    /// "📍 Casa Mono · with Lucia, Mike"
    private var extras: String? {
        let parts = [
            item.location.map { "📍 \($0)" },
            item.people.flatMap { $0.isEmpty ? nil : "with \($0.joined(separator: ", "))" },
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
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

/// Small previews of the images I'm sharing, each with an ✕ to take it out.
private struct ImageStrip: View {
    let images: [CaptureImage]
    let removable: Bool
    let remove: (CaptureImage) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(images) { image in
                    Image(uiImage: image.thumbnail)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 84, height: 84)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            if removable {
                                Button {
                                    remove(image)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.title3)
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, .black.opacity(0.6))
                                }
                                .buttonStyle(.borderless)
                                .padding(4)
                                .accessibilityLabel("Remove image")
                            }
                        }
                }
            }
            .padding(.vertical, 4)
        }
    }
}

import PhotosUI
import SwiftUI

/// "Tell me or ask me anything": a chat with wait. I type, talk or share a
/// photo; wait. adds things, changes things, answers questions about my plans,
/// and shows what it did with an Undo. Follow-ups work ("the work one").
struct CaptureView: View {
    /// How I opened it: the bar (type), the mic (record right away) or the photo button.
    enum Start { case typing, voice, photos }

    var start: Start = .typing

    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    @State private var draft = ""
    @State private var pending: [CaptureImage] = []
    @State private var keepPrivate = false
    @State private var stage: Stage = .idle
    @State private var recorder = VoiceRecorder()
    @State private var appeared = false
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showsPhotos = false
    @State private var showsCamera = false
    @State private var editorTarget: ItemEditorView.Target?
    /// A list or habit opened from a chat card.
    @State private var chatLink: ChatLink?

    private enum Stage: Equatable {
        case idle
        /// Recording my voice.
        case listening
        /// Turning the recording into text.
        case hearing
        /// Claude is working on it.
        case thinking
    }

    private var chat: ChatSession { ChatSession.shared }
    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var aiAvailable: Bool { sync.config != nil && !keepPrivate }
    /// Voice and images go through the backend, so they're off for private messages
    /// (the keyboard's own dictation mic stays on the phone).
    private var voiceAvailable: Bool { aiAvailable }
    private var imagesAvailable: Bool { aiAvailable }
    private var canSend: Bool { stage == .idle && (!trimmed.isEmpty || !pending.isEmpty) }
    private var isBusy: Bool { stage != .idle }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if chat.messages.isEmpty {
                            welcome
                        }
                        ForEach(chat.messages) { message in
                            row(message)
                                .id(message.id)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        if stage == .hearing || stage == .thinking {
                            TypingBubble(label: stage == .hearing ? "Writing down what you said" : "Thinking")
                                .id("typing")
                                .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                    .animation(.spring(duration: 0.3), value: chat.messages.count)
                    .animation(.easeOut(duration: 0.2), value: stage)
                }
                .defaultScrollAnchor(.bottom)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: chat.messages.count) { _, _ in
                    guard let last = chat.messages.last?.id else { return }
                    withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                }
                .onChange(of: stage) { _, newStage in
                    if newStage == .hearing || newStage == .thinking {
                        withAnimation { proxy.scrollTo("typing", anchor: .bottom) }
                    }
                }
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .onAppear(perform: firstAppear)
            .onChange(of: recorder.stoppedOnItsOwn) { _, stopped in
                if stopped, stage == .listening { Task { await finishListening() } }
            }
            .onChange(of: pickerItems) { _, picked in
                guard !picked.isEmpty else { return }
                Task { await load(picked) }
            }
            .onChange(of: keepPrivate) { _, isPrivate in
                if isPrivate { pending.removeAll() }  // photos can only be read by the AI
            }
            .onDisappear { recorder.cancel() }
            .photosPicker(
                isPresented: $showsPhotos, selection: $pickerItems,
                maxSelectionCount: max(1, CaptureImage.maxCount - pending.count), matching: .images)
            .fullScreenCover(isPresented: $showsCamera) {
                CameraPicker { photo in
                    if let image = CaptureImage(photo) { pending.append(image) }
                }
                .ignoresSafeArea()
            }
        }
        .tint(Theme.primary)
        .interactiveDismissDisabled(isBusy)
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
        .sheet(item: $chatLink) { link in
            ChatLinkSheet(link: link) { chatLink = nil }
                .environment(store)
        }
    }

    // MARK: - Messages

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 12) {
            WaitBubble {
                Text("Hey 👋 Tell me what's going on, change a plan, or ask me something. Spanglish is fine.")
                    .font(.body)
            }
            if aiAvailable {
                FlowChips(suggestions: ["Am I free tonight?", "What's tomorrow look like?", "What's coming up this week?"]) { text in
                    Task { await send(PendingSend(text: text, images: [])) }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ message: ChatMessage) -> some View {
        switch message.kind {
        case .mine(let text, let images):
            MyBubble(text: text, images: images)
        case .reply(let result, let undone):
            ReplyBubble(
                result: result, undone: undone,
                current: { item in store.items.first { $0.id == item.id } ?? item },
                open: { item in editorTarget = .edit(store.items.first { $0.id == item.id } ?? item) },
                location: { id in store.items.first { $0.id == id }?.location },
                errands: { item in
                    let lists = store.lists, entries = store.entries
                    return PlanLinks.errands(for: item, lists: lists, entries: entries)
                        + [PlanLinks.packing(for: item, lists: lists, entries: entries)].compactMap { $0 }
                },
                choose: { suggestion in
                    store.choose(suggestion)
                    Haptics.success()
                },
                undo: {
                    store.undoCapture(result)
                    chat.markUndone(message.id)
                    Haptics.light()
                },
                openLink: { chatLink = $0 })
        case .failed(let text, let retry):
            WaitBubble {
                VStack(alignment: .leading, spacing: 10) {
                    Text(text)
                    if let retry {
                        HStack(spacing: 16) {
                            Button("Try again") { Task { await run(retry, showMine: false) } }
                                .disabled(isBusy)
                            if !retry.text.isEmpty {
                                Button("Add it myself") { editorTarget = .newWithText(retry.text, keepPrivate: false) }
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                    }
                }
            }
        case .note(let text):
            WaitBubble {
                Text(text)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(spacing: 8) {
            if !keepPrivate && sync.config != nil && SensitiveCheck.looksSensitive(draft) {
                Banner(systemImage: "exclamationmark.shield",
                       text: "This looks private (health, IDs or banking). Tap the lock to keep it on your phone.")
            }
            if keepPrivate {
                Banner(systemImage: "lock.fill", text: "Private: stays on your phone. You'll fill in the details.")
            } else if sync.config == nil {
                Banner(systemImage: "icloud.slash",
                       text: "Connect your backend in Settings so wait. can sort things for you.")
            }
            if recorder.state == .denied {
                Banner(systemImage: "mic.slash", text: "Mic access is off: Settings app → wait. → Microphone.")
            }
            if !pending.isEmpty {
                ImageStrip(images: pending, removable: stage == .idle) { removed in
                    pending.removeAll { $0.id == removed.id }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if stage == .listening {
                RecordingBar(
                    level: recorder.level, elapsed: recorder.elapsed,
                    cancel: {
                        recorder.cancel()
                        stage = .idle
                    },
                    stop: { Task { await finishListening() } })
            } else {
                inputRow
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(.bar)
    }

    private var inputRow: some View {
        HStack(alignment: .bottom, spacing: 6) {
            Button {
                keepPrivate.toggle()
                Haptics.tap()
            } label: {
                Image(systemName: keepPrivate ? "lock.fill" : "lock.open")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(keepPrivate ? Theme.primary : Theme.secondaryText)
                    .frame(width: 34, height: 40)
            }
            .accessibilityLabel(keepPrivate ? "Private on" : "Private off")

            if imagesAvailable {
                Menu {
                    Button { showsPhotos = true } label: { Label("Photos & screenshots", systemImage: "photo") }
                    if CameraPicker.isAvailable {
                        Button { showsCamera = true } label: { Label("Camera", systemImage: "camera") }
                    }
                } label: {
                    Image(systemName: "photo")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                        .frame(width: 34, height: 40)
                } primaryAction: {
                    showsPhotos = true
                }
                .disabled(isBusy || pending.count >= CaptureImage.maxCount)
                .accessibilityLabel("Add a photo or screenshot")
            }

            TextField(pending.isEmpty ? "Tell me or ask me anything…" : "Anything to add? (optional)",
                      text: $draft, axis: .vertical)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Theme.inputBorder))

            if canSend || !voiceAvailable {
                Button {
                    Task { await sendDraft() }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.onPrimary)
                        .frame(width: 40, height: 40)
                        .background(Theme.primary.opacity(canSend ? 1 : 0.35), in: Circle())
                }
                .disabled(!canSend)
                .accessibilityLabel("Send")
            } else {
                Button {
                    Task { await startListening() }
                } label: {
                    Image(systemName: "mic.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.onPrimary)
                        .frame(width: 40, height: 40)
                        .background(Theme.primary, in: Circle())
                }
                .disabled(isBusy)
                .accessibilityLabel("Talk")
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("New chat") {
                chat.clear()
                draft = ""
                pending.removeAll()
            }
            .disabled(isBusy || chat.messages.isEmpty)
        }
        ToolbarItem(placement: .principal) {
            Text("wait.")
                .font(Theme.wordmark(size: 20))
                .foregroundStyle(Theme.primary)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Done") {
                recorder.cancel()
                dismiss()
            }
            .fontWeight(.semibold)
            .disabled(stage == .hearing || stage == .thinking)
        }
    }

    // MARK: - Actions

    private func firstAppear() {
        guard !appeared else { return }  // only the first time, not after the editor closes
        appeared = true
        chat.startFreshIfStale()
        switch start {
        case .voice where voiceAvailable:
            Task { await startListening() }
        case .photos where imagesAvailable:
            showsPhotos = true
        default:
            focused = true
        }
    }

    private func sendDraft() async {
        guard canSend else { return }
        let message = PendingSend(text: trimmed, images: pending)
        draft = ""
        pending = []
        await send(message)
    }

    private func send(_ message: PendingSend) async {
        guard stage == .idle else { return }
        guard aiAvailable else {
            // No AI: I fill it in myself, and it stays on my phone if I asked.
            editorTarget = .newWithText(message.text, keepPrivate: keepPrivate)
            return
        }
        await run(message, showMine: true)
    }

    private func run(_ message: PendingSend, showMine: Bool) async {
        let history = chat.history
        if showMine { chat.append(.mine(text: message.text, images: message.images.map(\.thumbnail))) }
        stage = .thinking
        focused = false
        let context = CaptureMapper.context(from: store.items, calendar: .current)
        let lists = ListContext.build(lists: store.lists, entries: store.entries)
        let memories = MemoryContext.build(store.memories)
        let habits = HabitContext.build(habits: store.habits, checks: store.habitChecks, now: Date(), calendar: .current)
        do {
            // Map links become the place's name and address for the AI; the exact spot
            // goes onto what it makes.
            let linked = await CaptureMapper.resolvingMapLinks(in: message.text)
            let plan = try await CaptureService.plan(
                linked.text, images: message.images.map(\.jpeg), history: history, context: context, lists: lists,
                memories: memories, habits: habits)
            // My items may have changed while wait. was thinking: change the latest versions.
            let latest = context.compactMapValues { old in store.items.first { $0.id == old.id } }
            var result = CaptureMapper.result(
                of: plan, context: latest, lists: lists, existingLists: store.lists,
                schedule: store.items, hours: store.dayHours(), memories: memories,
                learns: ItemStore.learnsFromChats, habits: habits, now: Date(), calendar: .current)
            CaptureMapper.attach(linked.places, to: &result)
            store.applyCapture(result)
            var checked = result
            checked.headsUp = store.realityCheck(result)
            if let discover = result.discover {
                // The phone looks around me; the AI never learns where I am.
                let nearby = await PlaceSearch.shared.nearby(discover.query, known: store.entries)
                checked.nearby = nearby.found
                checked.nearbyNote = nearby.problem
            }
            if !result.isEmpty || result.answer != nil { Haptics.success() }
            chat.append(.reply(checked, undone: false))
        } catch {
            chat.append(.failed(error.localizedDescription, retry: message))
        }
        stage = .idle
    }

    private func startListening() async {
        guard stage == .idle else { return }
        focused = false
        if await recorder.start() {
            Haptics.light()
            stage = .listening
        }
    }

    /// Stops recording, writes it down, and sends it, unless I was mid-message
    /// or it looks private (then it goes in the box for me to check).
    private func finishListening() async {
        guard stage == .listening else { return }
        guard let file = recorder.stop() else {
            stage = .idle  // too short to be anything
            return
        }
        Haptics.light()
        stage = .hearing
        do {
            let heard = try await TranscribeService.transcribe(file)
            stage = .idle
            if trimmed.isEmpty && !SensitiveCheck.looksSensitive(heard) {
                let message = PendingSend(text: heard, images: pending)
                pending = []
                await send(message)
            } else {
                draft = trimmed.isEmpty ? heard : trimmed + " " + heard
                focused = true
            }
        } catch {
            stage = .idle
            chat.append(.failed(error.localizedDescription, retry: nil))
        }
    }

    /// Turns picked photos into small JPEGs, up to the limit.
    private func load(_ picked: [PhotosPickerItem]) async {
        pickerItems = []
        for item in picked where pending.count < CaptureImage.maxCount {
            if let data = try? await item.loadTransferable(type: Data.self), let image = CaptureImage(data: data) {
                pending.append(image)
            }
        }
        if !pending.isEmpty { focused = true }  // room for "remind me to buy tickets"
    }
}

// MARK: - Bubbles

/// Mine: on the right, in the brand color.
private struct MyBubble: View {
    let text: String
    let images: [UIImage]

    var body: some View {
        HStack {
            Spacer(minLength: 56)
            VStack(alignment: .trailing, spacing: 6) {
                ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 150, height: 150)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                if !text.isEmpty {
                    Text(text)
                        .font(.body)
                        .foregroundStyle(Theme.onPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Theme.primary, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .textSelection(.enabled)
                }
            }
        }
    }
}

/// wait.'s: on the left, on a card.
struct WaitBubble<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack {
            content
                .foregroundStyle(Theme.text)
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.border))
            Spacer(minLength: 32)
        }
    }
}

/// One item card in a reply, with what happened to it.
private struct CardRow: Identifiable {
    let item: Item
    let tag: String?
    let change: CaptureChange?
    var id: String { item.id }
}

/// What wait. did and said for one message.
struct ReplyBubble: View {
    let result: CaptureResult
    let undone: Bool
    /// The item as it is now (I may have edited it since).
    let current: (Item) -> Item
    let open: (Item) -> Void
    /// Where a plan is now (to show which suggestion I picked).
    let location: (String) -> String?
    /// What's on my lists for a plan ("While you're at Target: conditioner").
    let errands: (Item) -> [PlanLinks.Errands]
    let choose: (PlaceSuggestion) -> Void
    let undo: () -> Void
    /// Tapping a list or habit card opens it.
    let openLink: (ChatLink) -> Void

    @Environment(ItemStore.self) private var store

    /// "🏋️ Gym logged for today · 2 of 3 this week"
    private func habitLine(_ change: HabitChange) -> String {
        let day = CaptureMapper.habitDayName(change.day, now: Date(), calendar: .current)
        guard change.checked else { return "\(change.habit.emoji) Took \(change.habit.name) off \(day)" }
        let progress = store.progress(change.habit)
        return "\(change.habit.emoji) \(change.habit.name) logged for \(day) · "
            + "\(progress.thisWeek) of \(progress.target) this week"
    }

    var body: some View {
        WaitBubble {
            VStack(alignment: .leading, spacing: 12) {
                if let answer = result.answer {
                    Text(answer)
                        .font(.body)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                    cards(result.answerItems.map { CardRow(item: $0, tag: nil, change: nil) })
                }

                if let summary = result.summary {
                    Text(summary)
                        .font(.body)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                } else if result.isEmpty && result.answer == nil && result.question == nil {
                    Text("I didn't catch anything to add or change.")
                }

                cards(result.created.filter { $0.sessionFor == nil }.map { CardRow(item: $0, tag: "New", change: nil) })
                cards(result.changes.map { CardRow(item: $0.after, tag: Self.tag(for: $0.kind), change: $0) })
                ForEach(ListCardRow.rows(for: result)) { row in
                    Button { openLink(.list(row.list.id)) } label: { ListCard(row: row) }
                        .buttonStyle(.plain)
                        .disabled(undone)
                }

                if !undone {
                    ForEach(errandRows) { row in
                        Button { openLink(.list(row.errands.list.id)) } label: { ErrandCard(row: row) }
                            .buttonStyle(.plain)
                    }
                }

                if !result.suggestions.isEmpty && !undone {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Need a spot? From your lists:")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                        ForEach(result.suggestions) { suggestion in
                            SuggestionChip(
                                suggestion: suggestion,
                                chosen: location(suggestion.itemId) == suggestion.entry.text,
                                choose: { choose(suggestion) })
                        }
                    }
                }

                if let discover = result.discover, !undone {
                    NearbySection(discover: discover, found: result.nearby, note: result.nearbyNote)
                }

                if !result.remembered.isEmpty || !result.forgotten.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(result.remembered) { memory in
                            Label("I'll remember: \(memory.text)", systemImage: "brain")
                        }
                        ForEach(result.forgotten) { memory in
                            Label("Forgot: \(memory.text)", systemImage: "eraser")
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .strikethrough(undone)
                }

                if !result.habitChanges.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(result.habitChanges) { change in
                            Button { openLink(.habit(change.habit.id)) } label: {
                                HStack(spacing: 6) {
                                    Text(habitLine(change))
                                        .multilineTextAlignment(.leading)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(undone)
                        }
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .strikethrough(undone)
                }

                if !result.pickedTimes.isEmpty && !undone {
                    Label(Self.pickedLine(result), systemImage: "clock.badge.checkmark")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !undone {
                    ForEach(Array(Deadlines.booked(in: result.created).enumerated()), id: \.offset) { _, group in
                        Label(
                            Deadlines.bookedLine(group.sessions, deadline: group.deadline, now: Date(), calendar: .current),
                            systemImage: "calendar.badge.clock")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !result.headsUp.isEmpty && !undone {
                    HeadsUp(notes: result.headsUp)
                }

                if let question = result.question {
                    Text(question)
                        .font(.body.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !result.isEmpty {
                    HStack {
                        Spacer()
                        if undone {
                            Label("Undone", systemImage: "arrow.uturn.backward")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.secondaryText)
                        } else {
                            Button(action: undo) {
                                Label("Undo", systemImage: "arrow.uturn.backward")
                                    .font(.footnote.weight(.semibold))
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
            .opacity(undone ? 0.55 : 1)
        }
    }

    /// For each plan or to-do this reply added or moved: what my lists have for it.
    private var errandRows: [ErrandRow] {
        let touched = result.created + result.changes
            .filter { $0.kind == .edited || $0.kind == .rescheduled }
            .map(\.after)
        return touched.flatMap { item in
            errands(current(item)).map { ErrandRow(item: item, errands: $0) }
        }
    }

    /// "I picked a free time for Laundry. Tap it to move it."
    private static func pickedLine(_ result: CaptureResult) -> String {
        let count = result.pickedTimes.count
        let names = (result.created + result.changes.map(\.after))
            .filter { result.pickedTimes.contains($0.id) }
            .map(\.title)
        if count == 1, let name = names.first {
            return "I picked a free time for \(name). Tap it to move it."
        }
        return "I picked free times for these \(count). Tap one to move it."
    }

    private static func tag(for kind: CaptureChange.Kind) -> String {
        switch kind {
        case .rescheduled: return "Moved"
        case .edited: return "Updated"
        case .completed: return "Done"
        case .dropped: return "Dropped"
        }
    }

    @ViewBuilder
    private func cards(_ rows: [CardRow]) -> some View {
        if !rows.isEmpty {
            VStack(spacing: 8) {
                ForEach(rows) { row in
                    Button { open(row.item) } label: {
                        ItemCard(item: undone ? row.item : current(row.item), tag: row.tag, change: row.change)
                    }
                    .buttonStyle(.plain)
                    .disabled(undone)
                }
            }
        }
    }
}

private struct ErrandRow: Identifiable {
    let item: Item
    let errands: PlanLinks.Errands

    var id: String { item.id + errands.id }
}

/// "While you're there · Groceries: conditioner, eggs, milk +2"
private struct ErrandCard: View {
    let row: ErrandRow

    private var isPacking: Bool { row.errands.list.kind == .packing }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ListIcon(symbol: row.errands.list.symbol, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(isPacking ? "Don't forget to pack" : "While you're there")
                    .font(.subheadline.weight(.semibold))
                Text("\(row.errands.list.name): " + PlanLinks.summary(row.errands.entries, shown: 5))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// "📍 Sunday in Brooklyn · on your to-try list   [Go here]"
private struct SuggestionChip: View {
    let suggestion: PlaceSuggestion
    let chosen: Bool
    let choose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: suggestion.list.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.primary)
                .frame(width: 32, height: 32)
                .background(Theme.surfaceSecondary, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(suggestion.entry.text)
                    .font(.subheadline.weight(.semibold))
                Text(suggestion.reason.isEmpty ? suggestion.list.name : suggestion.reason)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            if chosen {
                Label("Going", systemImage: "checkmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.primary)
            } else {
                Button("Go here", action: choose)
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.onPrimary)
                    .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// What one reply did to one list: "Groceries · Added: eggs, conditioner".
private struct ListCardRow: Identifiable {
    let list: ItemList
    let lines: [String]
    let isNew: Bool

    var id: String { list.id }

    static func rows(for result: CaptureResult) -> [ListCardRow] {
        let newIds = Set(result.newLists.map(\.id))
        var order: [String] = []
        var byList: [String: (list: ItemList, changes: [ListChange])] = [:]
        for change in result.listChanges {
            if byList[change.list.id] == nil {
                order.append(change.list.id)
                byList[change.list.id] = (change.list, [])
            }
            byList[change.list.id]?.changes.append(change)
        }
        return order.compactMap { id in
            guard let group = byList[id] else { return nil }
            var lines: [String] = []
            for (kind, label) in [(ListChange.Kind.added, "Added"), (.loved, "♥ Loved"), (.checked, "Checked off"), (.removed, "Removed")] {
                let texts = group.changes.filter { $0.kind == kind }.map { change in
                    change.after.store.map { "\(change.after.text) (\($0))" } ?? change.after.text
                }
                if !texts.isEmpty { lines.append("\(label): " + texts.joined(separator: ", ")) }
            }
            return ListCardRow(list: group.list, lines: lines, isNew: newIds.contains(id))
        }
    }
}

private struct ListCard: View {
    let row: ListCardRow

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ListIcon(symbol: row.list.symbol, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.list.name)
                    .font(.subheadline.weight(.semibold))
                ForEach(row.lines, id: \.self) { line in
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
                .padding(.top, 4)
            Text(row.isNew ? "New list" : "List")
                .font(.caption2.weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Theme.primarySoft, in: Capsule())
                .foregroundStyle(Theme.primary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// One item inside a reply: date tile, title, when and where, and what happened.
private struct ItemCard: View {
    let item: Item
    let tag: String?
    let change: CaptureChange?

    private var finished: Bool { change?.kind == .completed || change?.kind == .dropped }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                leading
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(finished)
                        .lineLimit(2)
                    if let detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                if let tag {
                    Text(tag)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.primarySoft, in: Capsule())
                        .foregroundStyle(Theme.primary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            // A place I picked (or linked): show where.
            if let place = item.place, !finished {
                PlaceMapPreview(place: place, height: 110)
            }
        }
        .background(Theme.background)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var leading: some View {
        if let start = item.startAt, item.timePrecision != .none {
            VStack(spacing: 0) {
                Text(start.formatted(.dateTime.month(.abbreviated)).uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.primary)
                Text(start.formatted(.dateTime.day()))
                    .font(.headline)
                    .monospacedDigit()
            }
            .frame(width: 42, height: 44)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.primary)
                .frame(width: 42, height: 44)
                .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    /// "Sat 11:00 AM → Sun 12:00 PM", or "7:30 PM · 📍 Body & Pole · with Mia".
    private var detail: String? {
        let now = Date()
        if let change, change.kind == .rescheduled {
            let before = ItemFormat.timeLabel(for: change.before, now: now, showsDay: true) ?? "No date"
            let after = ItemFormat.timeLabel(for: item, now: now, showsDay: true) ?? "No date"
            return "\(before) → \(after)"
        }
        if let change, change.kind == .edited, change.before.title != change.after.title {
            return "Was \u{201C}\(change.before.title)\u{201D}"
        }
        var parts: [String] = []
        if let time = ItemFormat.timeLabel(for: item, now: now, showsDay: true) { parts.append(time) }
        if let place = item.location { parts.append("📍 \(place)") }
        if let people = item.people, !people.isEmpty { parts.append("with \(people.joined(separator: ", "))") }
        if let who = item.waitingOn { parts.append("waiting on \(who)") }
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

/// "wait. is thinking…" with moving dots.
private struct TypingBubble: View {
    let label: String

    var body: some View {
        WaitBubble {
            HStack(spacing: 8) {
                Image(systemName: "ellipsis")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Theme.primary)
                    .symbolEffect(.variableColor.iterative, options: .repeating)
                Text(label)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .accessibilityLabel(label)
    }
}

/// Tappable example questions for an empty chat.
private struct FlowChips: View {
    let suggestions: [String]
    let pick: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { text in
                    Button { pick(text) } label: {
                        Text(text)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Theme.surfaceSecondary, in: Capsule())
                            .foregroundStyle(Theme.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// A small heads-up above the message box.
private struct Banner: View {
    let systemImage: String
    let text: String

    var body: some View {
        Label {
            Text(text)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Theme.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }
}

/// While I'm talking: cancel, my level, the time, and send.
struct RecordingBar: View {
    let level: Float
    let elapsed: TimeInterval
    let cancel: () -> Void
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: cancel) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 40, height: 40)
                    .background(Theme.surfaceSecondary, in: Circle())
            }
            .accessibilityLabel("Cancel recording")

            LevelMeter(level: level)
                .frame(height: 36)

            Text(clock)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)

            Button(action: stop) {
                Image(systemName: "arrow.up")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.onPrimary)
                    .frame(width: 44, height: 44)
                    .background(Theme.primary, in: Circle())
            }
            .accessibilityLabel("Done talking, send")
        }
        .padding(.vertical, 2)
    }

    private var clock: String {
        let whole = Int(elapsed)
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}

/// A row of bars that move with my voice, so I can see it's listening.
private struct LevelMeter: View {
    let level: Float
    private static let bars = 22

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<Self.bars, id: \.self) { index in
                Capsule()
                    .fill(Theme.primary)
                    .frame(width: 4, height: height(for: index))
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
        return max(4, 36 * CGFloat(Double(level) * shape * wobble))
    }
}

/// Small previews of the images I'm about to send, each with an ✕.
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
                        .frame(width: 72, height: 72)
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
                                .padding(3)
                                .accessibilityLabel("Remove image")
                            }
                        }
                }
            }
        }
    }
}

/// "Heads up" lines (RealityCheck): facts about what I just added, never a block.
struct HeadsUp: View {
    let notes: [RealityCheck.Note]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Heads up")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.warning)
            ForEach(notes) { note in
                Label {
                    Text(note.text)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: note.systemImage)
                        .foregroundStyle(Theme.warning)
                }
                .font(.footnote)
                .foregroundStyle(Theme.text)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The list or habit a chat card opens.
struct ChatLinkSheet: View {
    let link: ChatLink
    let close: () -> Void

    var body: some View {
        switch link {
        case .list(let id):
            NavigationStack {
                ListDetailView(listId: id)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done", action: close)
                        }
                    }
            }
            .tint(Theme.primary)
        case .habit(let id):
            HabitSheet(habitId: id)
        }
    }
}

/// Something a chat card opens.
enum ChatLink: Identifiable {
    case list(String)
    case habit(String)

    var id: String {
        switch self {
        case .list(let id): return "list-\(id)"
        case .habit(let id): return "habit-\(id)"
        }
    }
}

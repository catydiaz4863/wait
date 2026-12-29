import SwiftUI

/// "How'd today go?": I talk through my day and wait. takes what matters from it.
/// It marks done what I did, moves what I said I'd do later, logs habits, and learns
/// what I like ("Loves Marlowe's chilaquiles"). Nothing else is kept: the recording is
/// deleted once it's written down, and the words themselves aren't saved anywhere.
struct DebriefView: View {
    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss

    private enum Stage: Equatable {
        case ready, listening, hearing, thinking
    }

    @State private var stage: Stage = .ready
    @State private var recorder = VoiceRecorder()
    @State private var typing = false
    @State private var draft = ""
    @FocusState private var focused: Bool
    /// What wait. did with it, shown with Undo.
    @State private var result: CaptureResult?
    @State private var undone = false
    @State private var problem: String?
    /// Heard something that looks private: it went in the box to check first.
    @State private var looksPrivate = false
    @State private var editorTarget: ItemEditorView.Target?
    @State private var chatLink: ChatLink?
    @AppStorage(AIConsent.key) private var aiConsent = false
    @State private var asksConsent = false
    /// What I said before a phone call cut me off (H5): kept, not sent, until I keep
    /// talking or send it. Only while this is open; never saved.
    @State private var kept = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let result {
                        resultView(result)
                    } else {
                        intro
                        today
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if result == nil { controls }
            }
            .navigationTitle("Tonight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        recorder.cancel()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close")
                }
                if result == nil, stage == .ready {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Not tonight") {
                            Debrief.markHandled()
                            dismiss()
                        }
                    }
                }
            }
            .onChange(of: recorder.stoppedOnItsOwn) { _, stopped in
                if stopped, stage == .listening { Task { await finishListening() } }
            }
            .onDisappear { recorder.cancel() }
        }
        .tint(Theme.primary)
        .sheet(isPresented: $asksConsent) { AIConsentSheet() }
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
        .sheet(item: $chatLink) { link in
            ChatLinkSheet(link: link) { chatLink = nil }
                .environment(store)
        }
    }

    // MARK: - Before

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How'd today go?")
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.text)
            Text(brand: "Just talk. What you did, what didn't happen, anywhere you went and loved (or didn't). wait. checks things off and learns what you like.")
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Label("The recording and what you say aren't saved. Only what changed is.", systemImage: "lock")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
                .padding(.top, 2)
        }
    }

    /// Today at a glance, so I know what to talk about.
    @ViewBuilder
    private var today: some View {
        // Calendar events too, so the day's all there (never asked "did it happen?").
        let agenda = Agenda.build(from: store.items + store.phoneEvents, now: Date())
        // Then what I may have missed (yesterday, musts from the last few days), in
        // case I forgot: just listed, the talk takes care of it.
        let missed = Missed.items(store.items, now: Date(), calendar: .current, letGo: Missed.letGoIds())
        if !agenda.doneToday.isEmpty || !agenda.today.isEmpty || !missed.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(agenda.doneToday.prefix(4)) { item in
                    line(item.title, done: true)
                }
                ForEach(agenda.today.prefix(6)) { item in
                    line(item.title, done: false)
                }
                if !missed.isEmpty {
                    Text("From before")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                    ForEach(missed.prefix(4)) { item in
                        line(item.title, done: false)
                    }
                }
                let more = max(0, agenda.doneToday.count - 4) + max(0, agenda.today.count - 6)
                    + max(0, missed.count - 4)
                if more > 0 {
                    Text("+\(more) more")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func line(_ title: String, done: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(done ? Theme.primary : Theme.secondaryText)
            Text(title)
                .foregroundStyle(done ? Theme.secondaryText : Theme.text)
                .strikethrough(done)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    // MARK: - Talking

    private var controls: some View {
        VStack(spacing: 12) {
            if sync.config == nil {
                note("icloud.slash", "Connect your backend in Settings first.")
            }
            if recorder.state == .denied {
                note("mic.slash", "Mic access is off: Settings app → wait. → Microphone.")
            }
            if looksPrivate {
                note("lock", "That sounded private. Check it, then send.")
            }
            if let problem {
                note("exclamationmark.triangle", problem)
            }

            switch stage {
            case .listening:
                RecordingBar(
                    level: recorder.level, elapsed: recorder.elapsed,
                    cancel: {
                        recorder.cancel()
                        stage = .ready
                    },
                    stop: { Task { await finishListening() } })
            case .hearing, .thinking:
                HStack(spacing: 10) {
                    ProgressView()
                    Text(stage == .hearing ? "Writing it down…" : "Going through your day…")
                        .foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            case .ready where !aiConsent && sync.config != nil:
                // Talking it through needs the AI: ask first.
                VStack(spacing: 8) {
                    Text(brand: "Talking it through uses wait.'s AI chat, which is off.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                    Button {
                        asksConsent = true
                    } label: {
                        Text("See what's shared")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(Theme.onPrimary)
                    }
                    .buttonStyle(.plain)
                }
            case .ready:
                if typing {
                    typingRow
                } else if !kept.isEmpty {
                    keptCard
                } else {
                    talkButtons
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Theme.background)
    }

    private var talkButtons: some View {
        VStack(spacing: 10) {
            Button {
                Task { await startListening() }
            } label: {
                Label("Talk about it", systemImage: "mic.fill")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(Theme.onPrimary)
            }
            Button {
                typing = true
                focused = true
            } label: {
                Text("Type instead")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.primary)
        .disabled(sync.config == nil)
    }

    /// After a call: what I'd said so far, and picking up where I left off.
    private var keptCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            note("phone.down", "A call stopped the recording. What you said so far is kept, and nothing was sent.")
            Text(kept)
                .font(.footnote)
                .italic()
                .lineLimit(4)
                .foregroundStyle(Theme.text)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Button {
                Task { await startListening() }
            } label: {
                Label("Keep talking", systemImage: "mic.fill")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(Theme.onPrimary)
            }
            HStack {
                Button("Send what I said") {
                    let text = kept
                    Task { await send(text) }
                }
                Spacer()
                Button("Type the rest") {
                    draft = kept
                    kept = ""
                    typing = true
                    focused = true
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.primary)
        }
        .buttonStyle(.plain)
        .disabled(sync.config == nil)
    }

    private var typingRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Today I…", text: $draft, axis: .vertical)
                .lineLimit(1...8)
                .focused($focused)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Button {
                let text = draft
                Task { await send(text) }
            } label: {
                Image(systemName: "arrow.up")
                    .font(.body.weight(.bold))
                    .foregroundStyle(Theme.onPrimary)
                    .frame(width: 44, height: 44)
                    .background(Theme.primary, in: Circle())
            }
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sync.config == nil)
            .accessibilityLabel("Send")
        }
    }

    private func note(_ icon: String, _ text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.footnote)
            .foregroundStyle(Theme.secondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - After

    private func resultView(_ result: CaptureResult) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ReplyBubble(
                result: result, undone: undone,
                current: { item in store.items.first { $0.id == item.id } ?? item },
                open: { item in editorTarget = .edit(store.items.first { $0.id == item.id } ?? item) },
                location: { id in store.items.first { $0.id == id }?.location },
                errands: { _ in [] },
                choose: { suggestion in
                    store.choose(suggestion)
                    Haptics.success()
                },
                undo: {
                    store.undoCapture(result)
                    undone = true
                    Haptics.light()
                },
                openLink: { chatLink = $0 })

            Button {
                dismiss()
            } label: {
                Text("Good night 🌙")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(Theme.text)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Doing it

    private func startListening() async {
        problem = nil
        looksPrivate = false
        if await recorder.start(maxDuration: VoiceRecorder.debriefDuration) {
            Haptics.light()
            stage = .listening
        }
    }

    private func finishListening() async {
        guard stage == .listening else { return }
        let interrupted = recorder.wasInterrupted
        guard let file = recorder.stop() else {
            stage = .ready
            return
        }
        Haptics.light()
        stage = .hearing
        do {
            let words = try await TranscribeService.transcribe(file)  // deletes the recording
            stage = .ready
            // Picking up after a call: what I said before comes first.
            let heard = [kept, words].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }.joined(separator: " ")
            if interrupted {
                // A call cut me off: keep it, don't send it (H5).
                kept = heard
                return
            }
            kept = ""
            if SensitiveCheck.looksSensitive(heard) {
                draft = heard
                looksPrivate = true
                typing = true
                focused = true
            } else {
                await send(heard)
            }
        } catch {
            stage = .ready
            problem = error.localizedDescription
        }
    }

    private func send(_ text: String) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, stage == .ready else { return }
        focused = false
        problem = nil
        stage = .thinking
        let context = CaptureMapper.context(from: store.items + store.phoneEventsForChat, calendar: .current)
        let lists = ListContext.build(lists: store.lists, entries: store.entries)
        let memories = MemoryContext.build(store.memories)
        let habits = HabitContext.build(habits: store.habits, checks: store.habitChecks, now: Date(), calendar: .current)
        let schedules = ScheduleContext.build(store.schedules, now: Date(), calendar: .current)
        do {
            let plan = try await CaptureService.plan(
                text, context: context, lists: lists, memories: memories, habits: habits, schedules: schedules, mode: .debrief)
            let latest = context.compactMapValues { old in store.items.first { $0.id == old.id } }
            let result = CaptureMapper.result(
                of: plan, context: latest, lists: lists, existingLists: store.lists,
                schedule: store.itemsWithWork(), hours: store.dayHours(), memories: memories,
                learns: ItemStore.learnsFromChats, habits: habits, schedules: schedules, now: Date(), calendar: .current)
            store.applyCapture(result, detail: "debrief")
            draft = ""
            kept = ""
            Debrief.markHandled()
            Haptics.success()
            withAnimation { self.result = result }
        } catch {
            // Keep what I said so I can try again (typed, or what the mic heard).
            draft = text
            typing = true
            problem = error.localizedDescription
        }
        stage = .ready
    }
}

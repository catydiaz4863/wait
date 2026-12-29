import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// "Tell me or ask me anything": a chat with wait. I type, talk or share a
/// photo; wait. adds things, changes things, answers questions about my plans,
/// and shows what it did with an Undo. Follow-ups work ("the work one").
struct CaptureView: View {
    /// How I opened it: tapping wait. (type), the mic (record right away), the photo
    /// button, or holding wait. and talking (that recording, to write down and send).
    /// recorded: a hold on the wait. button, with the words heard live as a preview.
    /// prefilled: words from a tip, in the box; nothing sends until I tap send.
    /// reply: "wait. replied" tapped: the chat, to see it (no keyboard).
    enum Start { case typing, voice, photos, camera, recorded(URL, preview: String), whatNow, prefilled(String), pasted(UIImage), reply }

    var start: Start = .typing
    /// Where it was opened from (see ChatScreen).
    var screen: ChatScreen = .home
    /// How tall the chat sheet is, when it can be half or full: it goes full each time
    /// I send, and otherwise stays wherever I drag it (the keyboard going away doesn't move it).
    var detent: Binding<PresentationDetent>? = nil

    @Environment(ItemStore.self) private var store
    @Environment(SyncService.self) private var sync
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    @State private var draft = ""
    /// What it was opened on (61): tapping ✕ on the pill talks about anything instead.
    @State private var contextOn = true
    private var shownScreen: ChatScreen { contextOn ? screen : .home }
    /// Sent while offline: kept, and sent once the phone is back online.
    @State private var offlineQueue: PendingSend?
    /// A long paste going in parts (C5): the ones still to send, one after each reply.
    @State private var laterParts: [String] = []
    @State private var net = Connectivity.shared
    /// "✨ What should I do?" opened from a starter.
    @State private var showsWhatNow = false
    @State private var pending: [CaptureImage] = []
    @State private var keepPrivate = false
    @State private var stage: Stage = .idle
    @State private var recorder = VoiceRecorder()
    @State private var appeared = false
    @State private var pickerItems: [PhotosPickerItem] = []
    /// Chat tip buttons I've tapped: they go away.
    @State private var tappedTips: Set<String> = []
    @State private var showsPhotos = false
    @State private var showsCamera = false
    /// 🎬 A saved video to turn into instructions: picked, waiting above the box.
    @State private var showsVideos = false
    @State private var videoItem: PhotosPickerItem?
    @State private var pendingVideo: PendingVideo?
    /// "This video is 2:14…": why the video I picked can't go.
    @State private var videoProblem: String?
    @State private var editorTarget: ItemEditorView.Target?
    /// "See wait. Plus" under a limit line.
    @State private var showsPlus = false
    /// A list or habit opened from a chat card.
    @State private var chatLink: ChatLink?
    /// The evening I last talked through (or waved off): see Debrief.
    @AppStorage(Debrief.storageKey) private var debriefDay = ""

    private enum Stage: Equatable {
        case idle
        /// Recording my voice.
        case listening
        /// Turning the recording into text.
        case hearing
        /// Claude is working on it.
        case thinking
        /// 🎬 Reading a video: the sound written down, the words on screen read.
        case watching
    }

    private var chat: ChatSession { ChatSession.shared }
    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var aiAvailable: Bool { sync.config != nil && !keepPrivate && aiConsent }
    /// Said yes to the AI (setup or the ask): see AIConsent.
    @AppStorage(AIConsent.key) private var aiConsent = false
    @State private var asksConsent = false
    /// 42.3: tapped 🎙 or 📷 while AI chat is off.
    @State private var aiNeeded: AINeededSheet.Need?
    /// AI is off only because I haven't said yes (not private, not offline from the backend):
    /// 🎙 and 📷 stay, marked, and say what they need.
    private var offForConsent: Bool { sync.config != nil && !keepPrivate && !aiConsent }
    /// Voice and images go through the backend, so they're off for private messages
    /// (the keyboard's own dictation mic stays on the phone).
    private var voiceAvailable: Bool { aiAvailable }
    private var imagesAvailable: Bool { aiAvailable }
    private var canSend: Bool {
        stage == .idle && chat.replying == 0 && (!trimmed.isEmpty || !pending.isEmpty || pendingVideo != nil) && !tooLong
    }
    /// "Thinking…": this chat is waiting on wait., also after closing and reopening it.
    private var showsThinking: Bool { stage == .thinking || (stage == .idle && chat.replying > 0) }
    /// Longer than my plan takes. Private and no-AI messages stay on the phone, so any length is fine.
    private var tooLong: Bool { aiAvailable && trimmed.count > CaptureService.charLimit }
    /// "3,850 / 4,000", once a paste gets close to the limit.
    private var lengthNote: String? {
        let limit = CaptureService.charLimit
        guard aiAvailable, trimmed.count > limit * 4 / 5 else { return nil }
        return "\(trimmed.count.formatted()) / \(limit.formatted()) characters"
    }
    private var isBusy: Bool { stage != .idle }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    // A plain VStack: a lazy one could leave the view scrolled past its end
                    // (all blank) when "Thinking…" went away as the reply came in.
                    VStack(alignment: .leading, spacing: 14) {
                        if let pill = shownScreen.pill {
                            contextPill(pill)
                        }
                        if chat.messages.isEmpty {
                            if shownScreen.pill != nil {
                                contextStarters
                            } else {
                                welcome
                            }
                        }
                        ForEach(chat.messages) { message in
                            row(message)
                                .id(message.id)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                        if stage == .hearing || showsThinking || stage == .watching {
                            TypingBubble(label: stage == .hearing ? "Writing down what you said"
                                         : stage == .watching ? "Reading the video" : "Thinking")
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
                    // I just said something: open all the way, so I see it and the answer.
                    if case .mine = chat.messages.last?.kind, let detent, detent.wrappedValue != .large {
                        withAnimation { detent.wrappedValue = .large }
                    }
                    guard let last = chat.messages.last?.id else { return }
                    withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                }
                .onChange(of: stage) { _, newStage in
                    if newStage == .hearing || newStage == .thinking || newStage == .watching {
                        withAnimation { proxy.scrollTo("typing", anchor: .bottom) }
                    } else if let last = chat.messages.last?.id {
                        // The reply is in: make sure it's on screen once the layout settles.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                        }
                    }
                }
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .onAppear(perform: firstAppear)
            // The next part of a long paste, once the last one's reply is in (C5).
            .onChange(of: stage == .idle && chat.replying == 0) { _, ready in
                guard ready, !laterParts.isEmpty else { return }
                let next = laterParts.removeFirst()
                Task { await send(PendingSend(text: next, images: [])) }
            }
            .onChange(of: recorder.stoppedOnItsOwn) { _, stopped in
                if stopped, stage == .listening { Task { await finishListening() } }
            }
            .onChange(of: pickerItems) { _, picked in
                guard !picked.isEmpty else { return }
                Task { await load(picked) }
            }
            .onChange(of: videoItem) { _, picked in
                guard let picked else { return }
                Task { await loadVideo(picked) }
            }
            .onChange(of: keepPrivate) { _, isPrivate in
                if isPrivate {  // photos and videos can only be read by the AI
                    pending.removeAll()
                    dropVideo()
                }
            }
            .onDisappear { recorder.cancel() }
            .photosPicker(
                isPresented: $showsPhotos, selection: $pickerItems,
                // Videos show here too: a tap on the photo button goes straight to this picker,
                // so the menu's "Video" choice (a long press) is easy to miss.
                maxSelectionCount: max(1, CaptureImage.maxCount - pending.count), matching: .any(of: [.images, .videos]))
            .photosPicker(isPresented: $showsVideos, selection: $videoItem, matching: .videos)
            .fullScreenCover(isPresented: $showsCamera) {
                CameraPicker { photo in
                    if let image = CaptureImage(photo) { pending.append(image) }
                }
                .ignoresSafeArea()
            }
        }
        .tint(Theme.primary)
        .interactiveDismissDisabled(isBusy)
        .sheet(isPresented: $asksConsent) { AIConsentSheet() }
        .sheet(item: $aiNeeded) { need in AINeededSheet(need: need) }
        .onChange(of: net.isOnline) { _, online in
            // Back online: send what was kept, once.
            guard online, let kept = offlineQueue, stage == .idle else { return }
            offlineQueue = nil
            Task { await run(kept, showMine: false) }
        }
        .sheet(isPresented: $showsPlus) { PlusView() }
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
        .sheet(isPresented: $showsWhatNow) {
            WhatNowSheet(items: store.items, showsMoods: true, now: Date(), onTalk: { chat.askFocus() })
                .environment(store)
        }
        .sheet(item: $chatLink) { link in
            ChatLinkSheet(link: link) { chatLink = nil }
                .environment(store)
        }
    }

    // MARK: - Messages

    /// "🍳 Caldo de res · Recipes ✕" (61.3): what the chat is looking at.
    private func contextPill(_ text: String) -> some View {
        HStack(spacing: 6) {
            if let id = shownScreen.listId, let list = store.lists.first(where: { $0.id == id }) {
                ListGlyph(list: list, font: .caption.weight(.semibold), style: Theme.primary)
            }
            Text(text)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Button {
                withAnimation { contextOn = false }
                Haptics.tap()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.secondaryText)
            }
            .accessibilityLabel("Talk about anything instead")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Theme.surface, in: Capsule())
        .frame(maxWidth: .infinity)
    }

    /// 61.4: opened on a list or a thing, a picture is one tap.
    private var contextStarters: some View {
        VStack(spacing: 10) {
            if case .entry(_, _, let name, _) = shownScreen {
                Text("Tell me what's in \(name), or show me a picture.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            } else if case .list(_, let name) = shownScreen {
                Text("Opened from \(name)")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            if imagesAvailable {
                HStack(spacing: 8) {
                    Button { showsCamera = true } label: { Label("Take a picture", systemImage: "camera") }
                    Button { showsPhotos = true } label: { Label("Add from a picture", systemImage: "photo") }
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 12) {
            WaitBubble {
                Text("Hey 👋 What's on your mind? Type it, say it, or send a photo or a video. English, Spanish, Spanglish.")
                    .font(.body)
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(starters) { starter in
                    Button { starter.action() } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(starter.title)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.text)
                            Text(starter.detail)
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(starter.sparkle ? AnyShapeStyle(WhatNowSheet.sparkle) : AnyShapeStyle(Theme.surface),
                                    in: RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.inputBorder))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private struct Starter: Identifiable {
        let title: String
        let detail: String
        /// The ✨ look of a suggestion.
        var sparkle = false
        let action: () -> Void
        var id: String { title }
    }

    /// Up to 3 ways to start, for this time of day and what's going on.
    private var starters: [Starter] {
        let now = Date()
        let hour = Calendar.current.component(.hour, from: now)
        var list: [Starter] = []
        // Every evening, even after "Not tonight" on Home (the first thing at night).
        if Debrief.evening(of: now) != nil {
            let talked = !Debrief.offers(now: now, handled: debriefDay)
            list.append(Starter(
                title: talked ? "Anything else from today?" : "How'd today go?",
                detail: "Talk it through, I'll check things off") {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { AppRouter.shared.showsDebrief = true }
            })
        }
        // The same ✨ sheet as Home's, here every day (even with Home's ✨ off).
        list.append(Starter(title: "✨ What should I do?", detail: "Pick a mood, or something that matters",
                            sparkle: true) { showsWhatNow = true })
        // Two or more to-dos that could fit: help pick one (31.3).
        if PickThree.candidates(store.items, now: now, calendar: .current).count >= 2 {
            list.append(Starter(title: "🤔 Help me choose", detail: "Two things, one hour? I'll help pick") {
                chat.askChoose()
            })
        }
        if aiAvailable {
            let ask: (String, String, String) = hour < 12
                ? ("Plan my day", "What's on today and what fits", "What does my day look like today?")
                : hour >= 17
                ? ("Plan tomorrow", "What's on and where the gaps are", "What's tomorrow look like?")
                : ("Am I free tonight?", "Before you make plans", "Am I free tonight?")
            list.append(Starter(title: ask.0, detail: ask.1) {
                Task { await send(PendingSend(text: ask.2, images: [])) }
            })
            if list.count < 3 {
                list.append(Starter(title: "What's coming up this week?", detail: "Plans, due dates, the big stuff") {
                    Task { await send(PendingSend(text: "What's coming up this week?", images: [])) }
                })
            }
        }
        return Array(list.prefix(3))
    }

    /// Dashed buttons that fit what I just said ("⏰ Wake me up for Flight?"). Tapping one
    /// puts the words in the box; nothing sends until I do.
    @ViewBuilder
    private func tipButtons(for result: CaptureResult) -> some View {
        let tips = Tips.chatTips(created: result.created, wakeUps: result.wakeUps,
                                 used: TipLog.load().used, calendar: .current)
            .filter { !tappedTips.contains($0.id) }
        if !tips.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(tips) { tip in
                    Button {
                        Haptics.tap()
                        tappedTips.insert(tip.id)
                        draft = tip.text
                        focused = true
                    } label: {
                        Text(tip.label)
                            .font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .overlay(Capsule().strokeBorder(Theme.primary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                            .foregroundStyle(Theme.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Puts this in the message box")
                }
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private func row(_ message: ChatMessage) -> some View {
        switch message.kind {
        case .mine(let text, let images):
            MyBubble(text: text, images: images)
        case .reply(let result, let undone):
            VStack(alignment: .leading, spacing: 8) {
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
                    openLink: { chatLink = $0 },
                    isLatest: chat.lastReplyId == message.id && !isBusy,
                    add: {
                        var accepted = result
                        accepted.proposal = false
                        accepted.choices = []
                        // Something I edited since it was proposed keeps my edit.
                        accepted.changes = accepted.changes.filter { change in
                            store.items.first { $0.id == change.after.id }?.updatedAt == change.before.updatedAt
                        }
                        store.applyCapture(accepted)
                        chat.accept(message.id)
                        Haptics.success()
                    },
                    say: { text in
                        guard !isBusy else { return }
                        Task { await send(PendingSend(text: text, images: [])) }
                    })
                if !undone {
                    // "Remind Angel to…": a card to send it. Never on my own list unless I say so.
                    ForEach(result.friendAsks) { draft in
                        FriendAskSendCard(draft: draft, addToMine: { item in store.add([item], detail: "ai") })
                    }
                }
                if chat.lastReplyId == message.id && !isBusy && !undone && !result.proposal {
                    tipButtons(for: result)
                }
            }
        case .failed(let text, let retry):
            WaitBubble {
                VStack(alignment: .leading, spacing: 10) {
                    Text(text)
                    if CaptureService.CaptureError.offersPlus(text) {
                        Button {
                            showsPlus = true
                        } label: {
                            Text(brand: "See wait. Plus")
                        }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                    }
                    if let retry {
                        HStack(spacing: 16) {
                            Button("Try again") { offlineQueue = nil; Task { await run(retry, showMine: false) } }
                                .disabled(isBusy)
                            if !retry.text.isEmpty {
                                Button("Add it myself") { offlineQueue = nil; editorTarget = .newWithText(retry.text, keepPrivate: false) }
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
        case .focus(let ask):
            FocusBubble(
                ask: ask, live: chat.lastFocusId == message.id,
                change: { chat.setFocus(message.id, $0) },
                open: { item in editorTarget = .edit(store.items.first { $0.id == item.id } ?? item) },
                fun: { showsWhatNow = true })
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
                       text: "Can't reach wait. right now, so you'll fill in the details.")
            } else if !aiConsent {
                AIOffCard { asksConsent = true }
            }
            if tooLong {
                VStack(alignment: .leading, spacing: 6) {
                    Banner(systemImage: "text.badge.xmark",
                           text: CaptureService.CaptureError.tooLongText(limit: CaptureService.charLimit))
                    // Long, but it fits in a few parts: send it that way (C5).
                    if LongPaste.fits(trimmed, limit: CaptureService.charLimit) {
                        Button("Send it in \(LongPaste.parts(trimmed, limit: CaptureService.charLimit).count) parts") {
                            sendInParts()
                        }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                        .disabled(isBusy || chat.replying > 0)
                    }
                    if CaptureService.CaptureError.offersPlus(CaptureService.CaptureError.tooLongText(limit: CaptureService.charLimit)) {
                        Button { showsPlus = true } label: { Text(brand: "See wait. Plus") }
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.borderless)
                    }
                }
            }
            if let lengthNote {
                Text(lengthNote)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(tooLong ? Theme.error : Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if let videoProblem {
                Banner(systemImage: "film", text: videoProblem)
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
            if let pendingVideo {
                VideoChip(video: pendingVideo, removable: stage == .idle) { dropVideo() }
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

            if offForConsent {
                neededButton("mic.fill", label: "Talk (needs AI chat)") { aiNeeded = .talk }
                neededButton("photo", label: "Add a photo (needs AI chat)") { aiNeeded = .photo }
            }

            if imagesAvailable {
                Menu {
                    Button { showsPhotos = true } label: { Label("Photos, screenshots & videos", systemImage: "photo") }
                    if CameraPicker.isAvailable {
                        Button { showsCamera = true } label: { Label("Camera", systemImage: "camera") }
                    }
                    // 🎬 Saved or screen recorded, never a link: see VideoReader.
                    Button { showsVideos = true } label: {
                        Label("Video, up to 1:30", systemImage: "film")
                        Text("Saved or screen recorded")
                    }
                } label: {
                    Image(systemName: "photo")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                        .frame(width: 34, height: 40)
                } primaryAction: {
                    showsPhotos = true
                }
                .disabled(isBusy || pending.count >= CaptureImage.maxCount || pendingVideo != nil)
                .accessibilityLabel("Add a photo, screenshot or video")
            }

            TextField(pending.isEmpty && pendingVideo == nil ? "Tell me or ask me anything…" : "Anything to add? (optional)",
                      text: $draft, axis: .vertical)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Theme.inputBorder))

            if canSend || tooLong || !voiceAvailable {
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

    /// 🎙 or 📷, faded with a small ✕, while AI chat is off (42.2).
    private func neededButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 34, height: 40)
                .opacity(0.55)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryText)
                        .offset(x: -2, y: 4)
                }
        }
        .accessibilityLabel(label)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            // Easy to spot: an icon and a word in the theme color, not faint toolbar text.
            Button {
                chat.clear()
                draft = ""
                pending.removeAll()
                dropVideo()
            } label: {
                Label("New chat", systemImage: "square.and.pencil")
                    .labelStyle(.titleAndIcon)
                    .font(.subheadline.weight(.semibold))
            }
            .tint(Theme.primary)
            .disabled(isBusy || chat.messages.isEmpty)
            .accessibilityHint("Starts over with an empty chat")
        }
        ToolbarItem(placement: .principal) {
            Text("wait.")
                .font(Theme.wordmark(size: 20))
                .foregroundStyle(Theme.primary)
        }
        ToolbarItem(placement: .topBarTrailing) {
            // A filled pill so "close the chat" can't get lost.
            Button {
                recorder.cancel()
                dropVideo()
                dismiss()
            } label: {
                Text("Done")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.onPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Theme.primary, in: Capsule())
            }
            .buttonStyle(.plain)
            .opacity(stage == .hearing || stage == .thinking || stage == .watching ? 0.4 : 1)
            .disabled(stage == .hearing || stage == .thinking || stage == .watching)
        }
    }

    // MARK: - Actions

    private func firstAppear() {
        guard !appeared else { return }  // only the first time, not after the editor closes
        appeared = true
        chat.startFreshIfStale()
        VideoReader.removeLeftovers()  // wait. never keeps a video
        // Sent just before the app was closed: the reply may be waiting on the server.
        Task { await resumeLeftovers() }
        // Never said yes to the AI: ask once, the first time the chat opens.
        if !aiConsent, sync.config != nil, !UserDefaults.standard.bool(forKey: AIConsent.askedKey) {
            UserDefaults.standard.set(true, forKey: AIConsent.askedKey)
            asksConsent = true
        }
        switch start {
        case .voice where voiceAvailable:
            Task { await startListening() }
        case .photos where imagesAvailable:
            showsPhotos = true
        case .camera where imagesAvailable:
            showsCamera = true
        case .recorded(let file, let preview):
            Task { await heard(file, preview: preview) }
        case .whatNow:
            chat.askFocus()
        case .prefilled(let text):
            draft = text
            focused = true
        case .pasted(let picture) where imagesAvailable:
            // A copied screenshot (a recipe): ready to send, room to add words.
            if let image = CaptureImage(picture) { pending.append(image) }
            focused = true
        case .reply:
            break  // here to read the reply: no keyboard over it
        default:
            focused = true
        }
    }

    private func sendDraft() async {
        guard canSend else { return }
        if let video = pendingVideo {
            let note = trimmed
            draft = ""
            pendingVideo = nil
            await sendVideo(video, note: note)
            return
        }
        let message = PendingSend(text: trimmed, images: pending)
        draft = ""
        pending = []
        await send(message)
    }

    /// Too long for one message (C5): it goes as a few in a row, each with its own reply,
    /// with a heads-up about the limit first.
    private func sendInParts() {
        let parts = LongPaste.parts(trimmed, limit: CaptureService.charLimit)
        guard parts.count > 1, stage == .idle, chat.replying == 0 else { return }
        draft = ""
        let words = CaptureService.charLimit <= CaptureService.freeCharLimit ? "650" : "3,000"
        chat.append(.note("That's long, so it goes in \(parts.count) parts. The chat reads about \(words) words at a time."))
        laterParts = Array(parts.dropFirst())
        Task { await send(PendingSend(text: parts[0], images: [])) }
    }

    private func send(_ message: PendingSend) async {
        guard stage == .idle else { return }
        if message.images.isEmpty && FocusAsk.matchesChoose(message.text) {
            chat.append(.mine(text: message.text, images: []))
            chat.append(.focus(FocusAsk(choosing: true)))
            return
        }
        if message.images.isEmpty && FocusAsk.matches(message.text) {
            chat.append(.mine(text: message.text, images: []))
            chat.append(.focus(FocusAsk()))
            return
        }
        guard aiAvailable else {
            // No AI (46): easy ones are added on the phone with Undo; harder ones open the
            // form with what could be told. It stays on my phone if I asked.
            if message.images.isEmpty, let simple = simpleAdd(message.text) {
                chat.append(.mine(text: message.text, images: []))
                store.applyCapture(simple, detail: "phone")
                Haptics.success()
                chat.append(.reply(simple, undone: false))
                return
            }
            editorTarget = .newWithText(message.text, keepPrivate: keepPrivate)
            return
        }
        await run(message, showMine: true)
    }

    /// 46: what the phone can add by itself: one easy thing, or entries for the list that's open.
    private func simpleAdd(_ text: String) -> CaptureResult? {
        // A thing with a day or time first ("dentist tomorrow at 3" isn't a grocery).
        if var item = SimpleAdd.item(from: text) {
            if keepPrivate { item.keepPrivate = true }
            return CaptureResult(created: [item], changes: [], summary: nil, question: nil)
        }
        if contextOn, let openId = shownScreen.listId ?? AppRouter.shared.openList?.id,
           let list = store.lists.first(where: { $0.id == openId }),
           let entries = SimpleAdd.listEntries(from: text) {
            let changes = entries.map { entry in
                ListChange(kind: .added, list: list, before: nil, after: ListEntry(listId: list.id, text: entry))
            }
            return CaptureResult(created: [], changes: [], summary: nil, question: nil, listChanges: changes)
        }
        return nil
    }

    private func run(_ message: PendingSend, showMine: Bool) async {
        let history = chat.history
        if showMine { chat.append(.mine(text: message.text, images: message.images.map(\.thumbnail))) }
        if !message.images.isEmpty { TipLog.markUsed(.snap) }
        stage = .thinking
        // Counted on the chat, not this screen: the reply still comes if I close the chat or leave the app.
        chat.replying += 1
        defer { chat.replying -= 1 }
        focused = false
        let context = CaptureMapper.context(from: store.items + store.phoneEventsForChat, calendar: .current)
        let lists = ListContext.build(lists: store.lists, entries: store.entries)
        let memories = MemoryContext.build(store.memories)
        let habits = HabitContext.build(habits: store.habits, checks: store.habitChecks, now: Date(), calendar: .current)
        let schedules = ScheduleContext.build(store.schedules, now: Date(), calendar: .current)
        // "Like this morning's", "where did we go last month?": the phone searches my past
        // and sends only the matches (never ones marked Don't send to AI).
        let past = PastPlans.look(message.text, items: store.items, open: context, calendar: .current)
        do {
            // Map links become the place's name and address for the AI; the exact spot
            // goes onto what it makes.
            let linked = await CaptureMapper.resolvingMapLinks(in: message.text)
            let plan = try await CaptureService.plan(
                linked.text, images: message.images.map(\.jpeg), history: history, context: context, lists: lists,
                memories: memories, habits: habits, schedules: schedules, screen: shownScreen,
                friends: Friends.shared.friends.compactMap(\.name), past: past, video: message.video,
                links: store.links, declinedLinks: LinkDeclines.load())
            await show(plan, context: context, lists: lists, memories: memories, habits: habits, schedules: schedules,
                       past: past, said: linked.text, places: linked.places, images: message.images)
            // Asked about something private: say why it isn't in the answer (C9).
            if let note = PrivateMention.note(message.text, items: store.items) { chat.append(.note(note)) }
        } catch CaptureService.CaptureError.offline {
            offlineQueue = message
            chat.append(.failed("You're offline. I'll keep it here and send it once you're back.", retry: message))
        } catch {
            chat.append(.failed(error.localizedDescription, retry: message))
        }
        stage = .idle
    }

    /// A reply: saves what it did (or holds a proposal until Add these) and shows it.
    private func show(
        _ plan: CaptureService.Plan, context: [String: Item], lists: ListContext, memories: MemoryContext,
        habits: HabitContext, schedules: ScheduleContext, past: PastLook?, said: String, places: [Place],
        images: [CaptureImage]
    ) async {
        // My items may have changed while wait. was thinking: change the latest versions.
        let latest = context.compactMapValues { old in store.items.first { $0.id == old.id } }
        var result = CaptureMapper.result(
            of: plan, context: latest, lists: lists, existingLists: store.lists,
            schedule: store.itemsWithWork(), hours: store.dayHours(), memories: memories,
            learns: ItemStore.learnsFromChats, habits: habits, schedules: schedules, said: said,
            links: store.links, now: Date(), calendar: .current)
        if let past { PastPlans.apply(past, answerRefs: plan.answerRefs, to: &result) }
        CaptureMapper.attach(places, to: &result)
        // 🖼 A picture sent here stays on what it added (64.6), on this phone.
        if !images.isEmpty, !result.proposal {
            ListPhotos.attach(images.map(\.jpeg), to: &result)
        }
        if result.freeTimes != nil { TipLog.markUsed(.freeTime) }
        if result.proposal || (result.isEmpty && !result.choices.isEmpty) {
            // Talking it through: nothing is saved until I tap Add these.
            Haptics.light()
            chat.append(.reply(result, undone: false))
            return
        }
        store.applyCapture(result)
        // "Wake me up for this": set with the usual time (an hour before); details show it.
        for id in result.wakeUps {
            if let item = store.items.first(where: { $0.id == id }), item.timePrecision == .exact {
                await WakeUpCenter.shared.set(for: item)
            }
        }
        if !result.wakeUps.isEmpty { NotificationScheduler.shared.reschedule(items: store.items) }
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
    }

    /// Sent just before the app was closed: the server kept working on it, so pick the
    /// reply up and apply it, with my things looked up again by id (ReplySnapshot).
    private func resumeLeftovers() async {
        for snapshot in ReplyWatch.shared.leftovers() {
            chat.append(.mine(text: snapshot.said, images: []))
            let retry = PendingSend(text: snapshot.said, images: [])
            chat.replying += 1
            do {
                let plan = try await CaptureService.resumed(snapshot)
                let context = ReplySnapshot.find(snapshot.items, in: store.items + store.phoneEventsForChat)
                var lists = ListContext.build(lists: store.lists, entries: store.entries)
                lists.lists = ReplySnapshot.find(snapshot.lists, in: store.lists)
                lists.entries = ReplySnapshot.find(snapshot.entries, in: store.entries)
                var memories = MemoryContext.build(store.memories)
                memories.memories = ReplySnapshot.find(snapshot.memories, in: store.memories)
                var habits = HabitContext.build(habits: store.habits, checks: store.habitChecks, now: Date(), calendar: .current)
                habits.habits = ReplySnapshot.find(snapshot.habits, in: store.habits)
                var schedules = ScheduleContext.build(store.schedules, now: Date(), calendar: .current)
                schedules.schedules = ReplySnapshot.find(snapshot.schedules, in: store.schedules)
                let past = snapshot.past.isEmpty ? nil : PastLook(
                    asked: snapshot.said, searched: snapshot.pastSearched,
                    sent: ReplySnapshot.find(snapshot.past, in: store.items), keptOut: [])
                await show(plan, context: context, lists: lists, memories: memories, habits: habits, schedules: schedules,
                           past: past, said: snapshot.said, places: [], images: [])
            } catch CaptureService.CaptureError.offline {
                // The server doesn't have it (or I'm offline now): send it again.
                chat.append(.failed("The app closed before wait. could finish that. Send it again?", retry: retry))
            } catch CaptureService.CaptureError.notConnected {
                chat.append(.failed("The app closed before wait. could finish that. Send it again?", retry: retry))
            } catch {
                chat.append(.failed(error.localizedDescription, retry: retry))
            }
            chat.replying -= 1
        }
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
        await heard(file)
    }

    /// Writes a recording down and sends it, unless I was mid-message or it looks
    /// private (then it goes in the box for me to check).
    /// `preview`: the words heard live while holding. They show as my message right
    /// away, like any chat; the careful write-up replaces them when it's back.
    private func heard(_ file: URL, preview: String = "") async {
        guard voiceAvailable else {
            try? FileManager.default.removeItem(at: file)
            focused = true
            return
        }
        TipLog.markUsed(.holdToTalk)
        let quick = preview.trimmingCharacters(in: .whitespacesAndNewlines)
        var shown: UUID?
        if !quick.isEmpty, trimmed.isEmpty, aiAvailable, !SensitiveCheck.looksSensitive(quick) {
            shown = chat.append(.mine(text: quick, images: pending.map(\.thumbnail)))
        }
        stage = .hearing
        do {
            let heard = try await TranscribeService.transcribe(file)
            stage = .idle
            if trimmed.isEmpty && !SensitiveCheck.looksSensitive(heard) {
                let message = PendingSend(text: heard, images: pending)
                pending = []
                if let shown, aiAvailable {
                    chat.setText(shown, heard)
                    await run(message, showMine: false)
                } else {
                    await send(message)
                }
            } else {
                if let shown { chat.remove(shown) }
                draft = trimmed.isEmpty ? heard : trimmed + " " + heard
                focused = true
            }
        } catch {
            stage = .idle
            chat.append(.failed(error.localizedDescription, retry: shown == nil ? nil : PendingSend(text: quick, images: [])))
        }
    }

    // MARK: - 🎬 Videos

    /// A video from Photos: copied, measured, and stopped right here if it's over 1:30.
    private func loadVideo(_ item: PhotosPickerItem) async {
        videoItem = nil
        videoProblem = nil
        do {
            guard let picked = try await item.loadTransferable(type: PickedVideo.self) else {
                throw VideoReader.ReadError.unreadable
            }
            let video = try await VideoReader.prepare(picked.url)
            guard !VideoText.isTooLong(video.seconds) else {
                VideoReader.remove(video)
                videoProblem = VideoText.tooLongMessage(seconds: video.seconds)
                Haptics.light()
                return
            }
            dropVideo()
            pending.removeAll()  // a video goes by itself
            pendingVideo = video
            focused = true  // room for "the second recipe", "for 2 people"
        } catch {
            videoProblem = (error as? LocalizedError)?.errorDescription ?? VideoReader.ReadError.unreadable.errorDescription
        }
    }

    private func dropVideo() {
        if let pendingVideo { VideoReader.remove(pendingVideo) }
        pendingVideo = nil
        videoProblem = nil
    }

    /// Shows the video in the chat, reads it on the phone (deleting it after), then sends
    /// what was said and shown, with 3 frames, like any message.
    private func sendVideo(_ video: PendingVideo, note: String) async {
        guard stage == .idle, aiAvailable else {
            VideoReader.remove(video)
            return
        }
        chat.append(.mine(text: VideoText.bubble(seconds: video.seconds, note: note), images: [video.thumbnail]))
        stage = .watching
        focused = false
        do {
            let (shared, frames) = try await VideoReader.read(video)
            stage = .idle
            await run(PendingSend(text: note, images: frames, video: shared), showMine: false)
        } catch {
            stage = .idle
            chat.append(.failed(error.localizedDescription, retry: nil))
        }
    }

    /// Turns picked photos into small JPEGs, up to the limit.
    private func load(_ picked: [PhotosPickerItem]) async {
        pickerItems = []
        // 🎬 A video goes by itself: the first one picked, and the photos with it are left out.
        if let video = picked.first(where: { item in item.supportedContentTypes.contains { $0.conforms(to: .movie) } }) {
            await loadVideo(video)
            return
        }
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

import SwiftUI

/// The morning check-in: wait. keeps asking little things until I've been up long
/// enough. Easy taps first, then words, then real answers.
struct WakeUpChatView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var center = WakeUpCenter.shared
    @State private var text = ""
    @State private var sending = false
    /// Steps since the alarm, live (nil without step counting).
    @State private var steps: Int?
    @State private var confirmsEnd = false
    @FocusState private var typing: Bool

    var body: some View {
        // Refreshes so the next question appears on time.
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let wake = WakeUps.active(center.wakes, now: context.date)
                ?? center.wakes.filter { $0.finishedAt != nil }.max { ($0.finishedAt ?? .distantPast) < ($1.finishedAt ?? .distantPast) }
            NavigationStack {
                VStack(spacing: 0) {
                    if let wake {
                        // 41.5: how far into Stay with me.
                        if wake.finishedAt == nil, let progress = WakeUps.progress(wake, now: context.date) {
                            HStack(spacing: 8) {
                                ProgressView(value: Double(progress.done), total: Double(max(progress.of, 1)))
                                    .tint(Theme.primary)
                                Text("\(progress.done) of \(progress.of) min")
                                    .font(.caption)
                                    .foregroundStyle(Theme.secondaryText)
                                    .monospacedDigit()
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 6)
                        }
                        if let steps {
                            Label("\(steps) \(steps == 1 ? "step" : "steps") since the alarm", systemImage: "figure.walk")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(steps >= 100 ? Theme.primarySoft : Theme.surface, in: Capsule())
                                .foregroundStyle(steps >= 100 ? Theme.onPrimarySoft : Theme.text)
                                .padding(.top, 8)
                                .contentTransition(.numericText())
                                .animation(.default, value: steps)
                        }
                        messages(wake, now: context.date)
                        input(wake, now: context.date)
                    } else {
                        ContentUnavailableView("No wake-up right now", systemImage: "sun.max",
                                               description: Text("Set one from a morning plan."))
                    }
                }
                .background(Theme.background)
                .navigationTitle(wake?.title ?? "Wake-up")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    // 41.5: End on the left stops it for good; Hide on the right only hides this.
                    if let wake, wake.finishedAt == nil {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("End") { confirmsEnd = true }
                                .fontWeight(.semibold)
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(wake?.finishedAt == nil && wake != nil ? "Hide" : "Done") { dismiss() }
                    }
                }
                // 41.6: asks once, then it's over.
                .confirmationDialog("End this wake-up?", isPresented: $confirmsEnd, titleVisibility: .visible) {
                    Button("Yes, I'm up") {
                        Task {
                            await center.end()
                            Haptics.success()
                        }
                    }
                    Button("Keep going", role: .cancel) {}
                } message: {
                    Text("No more questions or alarms for this one.")
                }
            }
            .tint(Theme.primary)
        }
        .task {
            // Keeps the step count fresh while the chat is open.
            while !Task.isCancelled {
                if let wake = WakeUps.active(center.wakes, now: Date()) ?? center.wakes.first(where: { $0.finishedAt != nil }) {
                    steps = await WakeSteps.since(wake.wakeAt)
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func messages(_ wake: WakeUp, now: Date) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(wake.messages.filter { $0.at <= now }) { message in
                        bubble(message)
                            .id(message.id)
                    }
                    if let next = wake.nextPromptAt, next > now, wake.finishedAt == nil {
                        Text("Next check-in at \(next.formatted(date: .omitted, time: .shortened)). Miss it and the alarm comes back.")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 6)
                            .id("next")
                    }
                }
                .padding(16)
            }
            .onChange(of: wake.messages.filter { $0.at <= now }.count, initial: true) {
                withAnimation { proxy.scrollTo(wake.messages.filter { $0.at <= now }.last?.id, anchor: .bottom) }
            }
        }
    }

    private func bubble(_ message: WakeUp.Message) -> some View {
        HStack {
            if message.fromMe { Spacer(minLength: 50) }
            Text(message.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(message.fromMe ? Theme.primary : Theme.surface,
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .foregroundStyle(message.fromMe ? Theme.onPrimary : Theme.text)
            if !message.fromMe { Spacer(minLength: 50) }
        }
    }

    /// Buttons while I'm still sleepy, a text box after. Only when a question is up.
    @ViewBuilder
    private func input(_ wake: WakeUp, now: Date) -> some View {
        let questionUp = wake.finishedAt == nil && (wake.nextPromptAt.map { $0 <= now } ?? (wake.wakeAt <= now))
        Group {
            if wake.finishedAt != nil {
                Button {
                    dismiss()
                } label: {
                    Text("Bye ☀️")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .foregroundStyle(Theme.onPrimary)
                }
                .buttonStyle(.plain)
            } else if !questionUp {
                EmptyView()
            } else if WakeUps.level(of: wake) == .tap {
                VStack(spacing: 10) {
                    statusChips
                    HStack(spacing: 10) {
                        if wake.status == .rushing {
                            chip(WakeUps.stillGoing)
                        } else {
                            chip(WakeUps.imUp)
                            chip(WakeUps.fiveMore)
                        }
                    }
                }
            } else {
                VStack(spacing: 10) {
                    statusChips
                    HStack(spacing: 10) {
                        TextField(WakeUps.level(of: wake) == .word ? "A word or two…" : "A real answer…", text: $text)
                            .focused($typing)
                            .submitLabel(.send)
                            .onSubmit(send)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Theme.surface, in: Capsule())
                        Button(action: send) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.title)
                        }
                        .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || sending)
                        .accessibilityLabel("Send")
                    }
                    .onAppear { typing = true }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        if wake.finishedAt == nil && !wake.isQuick {
            Text("End stops it for good. Hide only hides this: the check-ins keep coming until it's done.")
                .font(.caption2)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.bottom, 6)
        }
    }

    /// "What are you doing?" in one tap: the chat goes with it.
    private var statusChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(WakeStatus.allCases, id: \.self) { status in
                    Button {
                        reply(status.chip)
                    } label: {
                        Text(status.chip)
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Theme.surfaceSecondary, in: Capsule())
                            .foregroundStyle(Theme.text)
                    }
                    .buttonStyle(.plain)
                    .disabled(sending)
                }
            }
        }
        .scrollClipDisabled()
    }

    private func chip(_ answer: String) -> some View {
        Button {
            reply(answer)
        } label: {
            Text(answer)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(Theme.text)
        }
        .buttonStyle(.plain)
        .disabled(sending)
    }

    private func send() {
        let answer = text
        guard !answer.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        text = ""
        reply(answer)
    }

    private func reply(_ answer: String) {
        sending = true
        Task {
            let outcome = await center.reply(answer)
            if case .finished = outcome { Haptics.success() } else { Haptics.tap() }
            sending = false
        }
    }
}

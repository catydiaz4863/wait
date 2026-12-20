import SwiftUI

/// Whether I said yes to wait.'s chat sending my words to the AI (Claude, by Anthropic).
/// Asked in setup, and again the first time I use the chat if I haven't said yes yet.
/// Until then the chat still works, but I fill in the details myself and nothing is sent.
enum AIConsent {
    static let key = "aiConsent"
    /// The chat already asked once on its own (after that, only from its "Turn on" line).
    static let askedKey = "aiConsentAsked"
    static var given: Bool { UserDefaults.standard.bool(forKey: key) }
    static func set(_ on: Bool) { UserDefaults.standard.set(on, forKey: key) }
}

/// What goes to the AI, and what doesn't. Used in setup, the chat's ask, and Settings.
struct AIConsentPoints: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            group("What it sees", [
                ("💬", "What you type or say, and pictures you send. Voice notes are turned into text first, then deleted."),
                ("📋", "Your plans, to-dos, lists, habits and work or school hours, so it can plan around them."),
                ("📅", "Calendar event names and times for the next 2 weeks, if you allow it in Settings → Calendars. Never who's invited or where."),
                ("🧠", "What wait. remembers about you. See or delete it in Settings → What wait. knows."),
                ("👥", "Your friends' names, so it spells them right."),
            ])
            group("What it doesn't", [
                ("🚫", "Not used to train AI."),
                ("🗑️", "Your messages aren't saved on wait.'s servers. Anthropic keeps them only briefly for safety checks, then deletes them."),
                ("🔒", "Tap the lock in the chat to keep a message on your phone. Nothing is sent."),
            ])
        }
        .font(.subheadline)
        .foregroundStyle(Theme.text)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func group(_ title: String, _ lines: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .tracking(0.6)
                .foregroundStyle(Theme.secondaryText)
            ForEach(lines, id: \.1) { emoji, text in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(emoji)
                    Text(text).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

enum AIConsentCopy {
    static let title = "wait.'s chat uses AI 🤖"
    static let subtitle = "When you type, talk or send a picture to wait., it goes to Claude, an AI made by Anthropic, so it can understand you and sort things out."
    /// 42.1: what won't work, so nothing feels broken later.
    static let offDetail = "You add things yourself. Talking, photos, the evening check-in and “when am I free?” in the chat need AI. Everything else works. Turn it on any time in Settings › Chat & AI."
}

/// The ask, when I open the chat (or tonight's check-in) without having said yes.
struct AIConsentSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(AIConsentCopy.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Theme.text)
                    Text(AIConsentCopy.subtitle)
                        .foregroundStyle(Theme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    AIConsentPoints()
                }
                .padding(20)
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 10) {
                    Button {
                        AIConsent.set(true)
                        Haptics.success()
                        dismiss()
                    } label: {
                        Text("Turn on AI chat")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(Theme.onPrimary)
                    }
                    .buttonStyle(.plain)
                    Button("Not now") { dismiss() }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.vertical, 6)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
        }
        .tint(Theme.primary)
    }
}

/// In the chat while AI is off: a short line and a way to turn it on.
struct AIOffCard: View {
    let turnOn: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .foregroundStyle(Theme.primary)
            Text("**AI chat is off.** You fill in the details. Talking, photos and the evening check-in need it.")
                .font(.footnote)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Turn on", action: turnOn)
                .font(.footnote.weight(.semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Settings → Chat & AI: the switch, and what goes where.
struct AIConsentSettingsView: View {
    @AppStorage(AIConsent.key) private var on = false

    var body: some View {
        Form {
            Section {
                Toggle("AI chat", isOn: $on)
            } footer: {
                Text(on ? AIConsentCopy.subtitle
                        : "Off: nothing is sent to the AI. You add things yourself, and voice notes, pictures and tonight's check-in are off.")
            }
            Section {
                AIConsentPoints()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Chat & AI")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 42.3: tapped 🎙 or 📷 while AI chat is off. What it needs, and one tap to turn it on.
struct AINeededSheet: View {
    enum Need: String, Identifiable {
        case talk, photo
        var id: String { rawValue }
    }

    let need: Need
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 14) {
            Text(need == .talk ? "🎙" : "📷").font(.system(size: 34))
            Text(need == .talk ? "Talking needs AI chat" : "Photos need AI chat")
                .font(.title3.weight(.heavy))
                .multilineTextAlignment(.center)
            Text(need == .talk
                 ? "Your words go to Claude to be sorted out, then the recording is deleted. Turn it on, or type instead."
                 : "wait. sends the picture to Claude to read it, once. It's never saved. Turn it on, or type instead.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                AIConsent.set(true)
                Haptics.success()
                dismiss()
            } label: {
                Text("Turn on AI chat")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.onPrimary)
            }
            .buttonStyle(.plain)
            Button {
                dismiss()
            } label: {
                Text("Not now")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Theme.surfaceSecondary, in: Capsule())
                    .foregroundStyle(Theme.text)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 22)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .presentationDetents([.height(380)])
        .presentationBackground(Theme.surface)
        .tint(Theme.primary)
    }
}

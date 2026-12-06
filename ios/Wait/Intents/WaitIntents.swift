import AppIntents

/// "Hey Siri, wait app brain dump" → "What should I add?" → "Grocery shopping next Friday."
/// Runs in the background and answers out loud; works from Shortcuts and the Action Button too.
/// Phrases avoid "tell" (Siri sends it to Messages), "add" / "remind" (Reminders) and "note"
/// (Notes). Most reliable of all: a personal shortcut with my own name for it.
struct TellWaitIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to wait."
    static let openAppWhenRun = false

    @Parameter(title: "What to add or ask", requestValueDialog: "What should I add?")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = await SiriCapture.handle(text)
        return .result(dialog: "\(reply)")
    }
}

/// Opens wait. straight into the chat, listening. The one for the Action Button.
struct TalkToWaitIntent: AppIntent {
    static let title: LocalizedStringResource = "Talk to wait."
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.openCapture(.voice)
        return .result()
    }
}

/// Ready-made in Siri and the Shortcuts app, no setup.
struct WaitShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TellWaitIntent(),
            phrases: [
                "\(.applicationName) brain dump",
                "Brain dump in \(.applicationName)",
                "Capture in \(.applicationName)",
                "Ask \(.applicationName)",
                "Check \(.applicationName)",
            ],
            shortTitle: "Brain dump",
            systemImageName: "text.bubble")
        AppShortcut(
            intent: TalkToWaitIntent(),
            phrases: [
                "Talk to \(.applicationName)",
                "Open \(.applicationName) and listen",
                "Start \(.applicationName)",
            ],
            shortTitle: "Talk to wait.",
            systemImageName: "mic")
    }
}

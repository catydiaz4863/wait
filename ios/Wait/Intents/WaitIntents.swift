import AppIntents

/// "Hey Siri, add to wait." → "What should I add?" → "Grocery shopping next Friday."
/// Runs in the background and answers out loud; works from Shortcuts and the Action Button too.
/// (No "tell" phrases: Siri treats "tell <name>" as a message to a contact.)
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
                "Add to \(.applicationName)",
                "Add something to \(.applicationName)",
                "Put it in \(.applicationName)",
                "Ask \(.applicationName)",
                "New \(.applicationName) plan",
            ],
            shortTitle: "Add to wait.",
            systemImageName: "text.bubble")
        AppShortcut(
            intent: TalkToWaitIntent(),
            phrases: [
                "Talk to \(.applicationName)",
                "Open \(.applicationName) and listen",
            ],
            shortTitle: "Talk to wait.",
            systemImageName: "mic")
    }
}

import AppIntents

/// "Hey Siri, tell wait." → "What should I tell wait.?" → "Need milk and eggs from Target."
/// Runs in the background and answers out loud; works from Shortcuts and the Action Button too.
struct TellWaitIntent: AppIntent {
    static let title: LocalizedStringResource = "Tell wait."
    static let openAppWhenRun = false

    @Parameter(title: "What to tell wait.", requestValueDialog: "What should I tell wait.?")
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
                "Tell \(.applicationName)",
                "Add to \(.applicationName)",
                "Ask \(.applicationName)",
            ],
            shortTitle: "Tell wait.",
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

import Foundation

/// "Tell wait." from Siri, Shortcuts or the Action Button: the same as typing it in
/// the chat, without opening the app. The exchange lands in the chat, so Undo is
/// there next time I open it. Private-looking words, or no connection, become a
/// plain item on my phone instead.
@MainActor
enum SiriCapture {
    static func handle(_ text: String, store: ItemStore = .shared, now: Date = Date()) async -> String {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty else { return "I didn't catch anything." }

        if SensitiveCheck.looksSensitive(said) {
            return addLocally(said, keepPrivate: true, store: store, now: now)
                + " It looked private, so it stays on your phone."
        }

        let chat = ChatSession.shared
        chat.startFreshIfStale(now: now)
        let context = CaptureMapper.context(from: store.items, calendar: .current)
        let lists = ListContext.build(lists: store.lists, entries: store.entries)
        let memories = MemoryContext.build(store.memories)
        do {
            let plan = try await CaptureService.plan(
                said, history: chat.history, context: context, lists: lists, memories: memories)
            let latest = context.compactMapValues { old in store.items.first { $0.id == old.id } }
            let result = CaptureMapper.result(
                of: plan, context: latest, lists: lists, existingLists: store.lists,
                schedule: store.items, hours: store.dayHours(), memories: memories,
                learns: ItemStore.learnsFromChats, now: Date(), calendar: .current)
            store.applyCapture(result)
            chat.append(.mine(text: said, images: []))
            chat.append(.reply(result, undone: false))
            return spoken(result)
        } catch {
            // No backend, no budget left, or no signal: don't lose the thought.
            return addLocally(said, keepPrivate: false, store: store, now: now)
                + " I couldn't reach the AI, so I added it as you said it."
        }
    }

    /// What Siri reads back.
    static func spoken(_ result: CaptureResult) -> String {
        if let answer = result.answer { return answer }
        if let question = result.question {
            return result.isEmpty ? question + " Open wait. to answer." : (result.summary ?? "Done.") + " " + question
        }
        if result.isEmpty { return "I wasn't sure what to do with that. Open wait. to try again." }
        return result.summary ?? "Done."
    }

    private static func addLocally(_ text: String, keepPrivate: Bool, store: ItemStore, now: Date) -> String {
        guard let item = QuickAdd.item(from: text, keepPrivate: keepPrivate, now: now, calendar: .current) else {
            return "I didn't catch anything."
        }
        store.add(item)
        return QuickAdd.confirmation(item, now: now, calendar: .current)
    }
}

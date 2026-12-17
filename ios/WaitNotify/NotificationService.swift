import Intents
import UserNotifications

/// A friend's notification shows their face instead of the app's icon, like a text from
/// them. Only the friend's id and name come with it; the face is already on this phone.
/// My own reminders never come through here and keep the wait. icon.
final class NotificationService: UNNotificationServiceExtension {
    private var deliver: ((UNNotificationContent) -> Void)?
    private var original: UNNotificationContent?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        deliver = contentHandler
        original = request.content
        guard let from = request.content.userInfo["from"] as? [String: Any],
              let id = from["id"] as? String, !id.isEmpty,
              let name = from["name"] as? String, !name.isEmpty else {
            finish(request.content)
            return
        }

        // The sender's name becomes the title, so what happened goes in the line under it.
        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        content.body = Self.sentence(title: request.content.title, body: request.content.body)

        let face = FriendFace.imageData(id: id, name: name).map { INImage(imageData: $0) }
        let sender = INPerson(personHandle: INPersonHandle(value: id, type: .unknown), nameComponents: nil,
                              displayName: name, image: face, contactIdentifier: nil, customIdentifier: id)
        let intent = INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText,
                                         content: content.body, speakableGroupName: nil,
                                         conversationIdentifier: request.content.userInfo["groupId"] as? String ?? id,
                                         serviceName: nil, sender: sender, attachments: nil)
        intent.setImage(face, forParameterNamed: \.sender)
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        interaction.donate { [weak self] _ in
            // Without the permission this throws: it still shows, with the app's icon.
            self?.finish((try? content.updating(from: intent)) ?? request.content)
        }
    }

    override func serviceExtensionTimeWillExpire() {
        if let original { finish(original) }
    }

    private func finish(_ content: UNNotificationContent) {
        deliver?(content)
        deliver = nil
    }

    /// "Angel is in" + "Secret Santa" → "Angel is in · Secret Santa".
    static func sentence(title: String, body: String) -> String {
        [title, body].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

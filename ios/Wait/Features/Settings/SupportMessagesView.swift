import SwiftUI

/// Settings › For testing › Support messages (the owner only, Y1): what people sent with the
/// Support form on the website, newest first. Opening one marks it read; Reply opens Mail.
struct SupportMessagesView: View {
    @State private var messages: [Message] = []
    @State private var loading = true
    @State private var problem: String?

    struct Message: Decodable, Identifiable {
        let id: Int
        let name: String
        let email: String
        let topic: String
        let message: String
        let createdAt: String
        var read: Bool

        var date: Date { SyncWire.date(from: createdAt) ?? Date() }
    }

    private struct MessageList: Decodable { let messages: [Message] }
    private struct ReadBody: Encodable { let id: Int }

    var body: some View {
        Form {
            if let problem {
                Text(problem).foregroundStyle(Theme.error)
            }
            if !loading && messages.isEmpty && problem == nil {
                Section {
                    Text("No messages yet.")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
            }
            ForEach($messages) { $message in
                NavigationLink {
                    detail(message)
                        .task {
                            guard !message.read else { return }
                            message.read = true
                            _ = try? await ServerCall.post("v1/support/read", json: ReadBody(id: message.id))
                        }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            if !message.read {
                                Circle().fill(Theme.primary).frame(width: 8, height: 8)
                            }
                            Text(message.name).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(message.date.formatted(.relative(presentation: .named)))
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        Text(message.topic).font(.caption.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                        Text(message.message).font(.footnote).lineLimit(2).foregroundStyle(Theme.secondaryText)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Support messages")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if loading { ProgressView() } }
        .task { await load() }
        .refreshable { await load() }
    }

    private func detail(_ message: Message) -> some View {
        Form {
            Section {
                LabeledContent("From", value: message.name)
                LabeledContent("Email", value: message.email)
                LabeledContent("About", value: message.topic)
                LabeledContent("Sent", value: message.date.formatted(date: .abbreviated, time: .shortened))
            }
            Section("Message") {
                Text(message.message).textSelection(.enabled)
            }
            if let mail = mailLink(message) {
                Section {
                    Link(destination: mail) { Label("Reply by email", systemImage: "envelope") }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(message.topic)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func mailLink(_ message: Message) -> URL? {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = message.email
        parts.queryItems = [URLQueryItem(name: "subject", value: "Re: \(message.topic)")]
        return parts.url
    }

    @MainActor
    private func load() async {
        defer { loading = false }
        do {
            messages = try await ServerCall.get("v1/support/messages", as: MessageList.self)?.messages ?? []
            problem = nil
        } catch {
            problem = "Couldn't load support messages. Pull to try again."
        }
    }
}

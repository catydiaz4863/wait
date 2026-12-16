import SwiftUI

/// Settings → For testing → Crashes (the owner only): what broke lately, newest first.
/// To see the exact code line, match the report with the build in Xcode's Organizer.
struct CrashesView: View {
    @State private var crashes: [Crash] = []
    @State private var loading = true
    @State private var problem: String?

    var body: some View {
        Form {
            if let problem {
                Text(problem).foregroundStyle(Theme.error)
            }
            if !loading && crashes.isEmpty && problem == nil {
                Section {
                    Text("🎉 No crashes in the last 30 days.")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
            }
            ForEach(crashes) { crash in
                VStack(alignment: .leading, spacing: 4) {
                    Text(crash.summary).font(.subheadline.weight(.semibold))
                    Text([crash.appVersion.map { "v\($0)" }, crash.osVersion, crash.device]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                    Text(crash.date.formatted(.relative(presentation: .named)))
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(.vertical, 2)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Crashes")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if loading { ProgressView() } }
        .task { await load() }
        .refreshable { await load() }
    }

    @MainActor
    private func load() async {
        defer { loading = false }
        guard let config = SyncService.shared.config else { return }
        var request = URLRequest(url: config.baseURL.appendingPathComponent("v1/crashes"))
        request.timeoutInterval = 20
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            crashes = try JSONDecoder().decode(CrashList.self, from: data).crashes
            problem = nil
        } catch {
            problem = "Couldn't load crashes. Pull to try again."
        }
    }

    private struct CrashList: Decodable { let crashes: [Crash] }

    struct Crash: Decodable, Identifiable {
        let id: String
        let createdAt: String
        let kind: String
        let appVersion: String?
        let osVersion: String?
        let device: String?
        let summary: String

        var date: Date {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: createdAt) ?? Date()
        }
    }
}

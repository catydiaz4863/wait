import SwiftUI

/// Settings → For testing → Reports (the owner only): open reports, oldest first, and
/// what to do about each. A push says when a new one comes in. We promise to look
/// within a few days.
struct ReportsView: View {
    @State private var reports: [OpenReport] = []
    @State private var loading = true
    @State private var problem: String?

    var body: some View {
        Form {
            if let problem {
                Text(problem).foregroundStyle(Theme.error)
            }
            if !loading && reports.isEmpty && problem == nil {
                Section {
                    Text("🎉 No open reports.")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
            }
            ForEach(reports) { report in
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(report.nameNow ?? report.nameThen ?? "No name")
                            .font(.headline)
                        if let then = report.nameThen, then != report.nameNow {
                            Text("Was called \"\(then)\" when reported")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        Text(report.reasonTitle).font(.subheadline.weight(.semibold))
                        if let note = report.note {
                            Text("“\(note)”").font(.subheadline)
                        }
                        Text("\(report.date.formatted(.relative(presentation: .named))) · reported \(report.timesReported)× in all")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .padding(.vertical, 4)
                    if report.hasPicture {
                        Button("Remove their picture", role: .destructive) { handle(report, "picture") }
                    }
                    if report.nameNow != nil {
                        Button("Remove their name", role: .destructive) { handle(report, "name") }
                    }
                    Button("Looked at it, nothing to do") { handle(report, "none") }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Reports")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if loading { ProgressView() } }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            let (data, code) = try await Self.send("v1/reports", method: "GET")
            guard code == 200 else { throw URLError(.badServerResponse) }
            reports = try JSONDecoder().decode(ReportList.self, from: data).reports
            problem = nil
        } catch {
            problem = "Couldn't load reports. Pull to try again."
        }
        loading = false
    }

    private func handle(_ report: OpenReport, _ action: String) {
        Task {
            do {
                let (_, code) = try await Self.send("v1/reports/handled", method: "POST",
                                                    body: ["id": report.id, "action": action])
                guard code == 200 else { throw URLError(.badServerResponse) }
                Haptics.success()
                reports.removeAll { $0.id == report.id }
            } catch {
                problem = "Couldn't save that. Try again."
            }
        }
    }

    private struct ReportList: Decodable { let reports: [OpenReport] }

    struct OpenReport: Decodable, Identifiable {
        let id: String
        let reason: String
        let note: String?
        let createdAt: String
        let nameThen: String?
        let nameNow: String?
        let hasPicture: Bool
        let timesReported: Int

        var date: Date {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: createdAt) ?? Date()
        }

        var reasonTitle: String {
            Friends.ReportReason(rawValue: reason)?.title ?? reason
        }
    }

    @MainActor
    private static func send(_ path: String, method: String, body: [String: String]? = nil) async throws -> (Data, Int) {
        guard let config = SyncService.shared.config else { throw URLError(.userAuthenticationRequired) }
        var request = URLRequest(url: config.baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

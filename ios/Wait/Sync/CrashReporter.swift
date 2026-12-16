import Foundation
import MetricKit

/// Apple's crash and hang reports (MetricKit), sent to the backend so we hear when wait.
/// breaks. iOS hands them over a while after the crash, usually on the next launch.
/// Not linked to anyone, kept 30 days. Off with Settings → Help → Send crash reports.
final class CrashReporter: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashReporter()
    static let enabledKey = "sendCrashReports"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    func start() {
        MXMetricManager.shared.add(self)
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        guard Self.isEnabled else { return }
        var reports: [(String, Data)] = []
        for payload in payloads {
            for crash in payload.crashDiagnostics ?? [] { reports.append(("crash", crash.jsonRepresentation())) }
            for hang in payload.hangDiagnostics ?? [] { reports.append(("hang", hang.jsonRepresentation())) }
        }
        guard !reports.isEmpty else { return }
        Task { @MainActor in
            for (kind, json) in reports.prefix(10) { await Self.send(kind: kind, json: json) }
        }
    }

    @MainActor
    private static func send(kind: String, json: Data) async {
        guard let config = SyncService.shared.config,
              let diagnostic = try? JSONSerialization.jsonObject(with: json),
              let body = try? JSONSerialization.data(withJSONObject: ["kind": kind, "diagnostic": diagnostic])
        else { return }
        var request = URLRequest(url: config.baseURL.appendingPathComponent("v1/crashes"))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        _ = try? await URLSession.shared.data(for: request)
    }
}

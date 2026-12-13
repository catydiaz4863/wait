import Foundation

/// Sends a voice note to the backend, which turns it into text (Workers AI,
/// made for English and Spanish mixed). See backend/src/transcribe.ts.
enum TranscribeService {
    enum TranscribeError: LocalizedError {
        case notConnected
        case notConfigured
        case nothingHeard
        case failed(String)
        case offline

        var errorDescription: String? {
            switch self {
            case .notConnected: return "Connect your backend in Settings → Backup & your data to use voice."
            case .notConfigured: return "Voice isn't set up on the backend yet (the Workers AI binding)."
            case .nothingHeard: return "I didn't hear anything. Try again, a little closer?"
            case .failed(let reason): return "Couldn't hear that right now (\(reason))."
            case .offline: return "You're offline."
            }
        }
    }

    /// Which speech-to-text engine the backend uses. Picked in Settings.
    enum Engine: String, CaseIterable, Identifiable {
        case whisper, nova

        static let storageKey = "voiceEngine"
        var id: String { rawValue }
        var label: String {
            switch self {
            case .whisper: return "Whisper"
            case .nova: return "Nova-3"
            }
        }

        static var current: Engine {
            UserDefaults.standard.string(forKey: storageKey).flatMap(Engine.init) ?? .whisper
        }
    }

    private struct Response: Decodable {
        let text: String
    }

    private struct ErrorBody: Decodable {
        let error: String
    }

    /// Deletes the file when done, whatever happens: recordings don't pile up.
    @MainActor
    static func transcribe(_ file: URL) async throws -> String {
        defer { try? FileManager.default.removeItem(at: file) }
        guard let config = SyncService.shared.config else { throw TranscribeError.notConnected }

        var components = URLComponents(
            url: config.baseURL.appendingPathComponent("v1/transcribe"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "engine", value: Engine.current.rawValue)]
        // Friends' names, so voice spells "Hasbanny" right.
        let names = Friends.shared.friends.compactMap(\.name).prefix(30).joined(separator: ",")
        if !names.isEmpty { components?.queryItems?.append(URLQueryItem(name: "names", value: names)) }
        guard let url = components?.url else { throw TranscribeError.notConnected }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("audio/mp4", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        let audio = try Data(contentsOf: file)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.upload(for: request, from: audio)
        } catch let error as URLError where error.code == .notConnectedToInternet {
            throw TranscribeError.offline
        }

        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let reason = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error ?? "HTTP \(code)"
            switch reason {
            case "voice_not_configured": throw TranscribeError.notConfigured
            case "audio_too_short": throw TranscribeError.nothingHeard
            default: throw TranscribeError.failed(reason)
            }
        }
        let text = try JSONDecoder().decode(Response.self, from: data).text
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw TranscribeError.nothingHeard }
        return text
    }
}

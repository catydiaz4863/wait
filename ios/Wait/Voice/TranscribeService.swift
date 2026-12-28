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
        /// 🎬 The server measured a video's sound at over 1:30.
        case videoTooLong(seconds: Int)

        var errorDescription: String? {
            switch self {
            case .notConnected: return "Can't reach wait. right now. Try again in a bit, or type it."
            case .notConfigured: return "Talking isn't working right now. Type it for now."
            case .nothingHeard: return "I didn't hear anything. Try again, a little closer?"
            // The reason stays out of sight: it's for us, not the person.
            case .failed: return "Couldn't hear that right now. Try again, or type it."
            case .offline: return "You're offline. Try again once you're back, or type it."
            case .videoTooLong(let seconds): return VideoText.tooLongMessage(seconds: Double(seconds))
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
        var seconds: Int? = nil
    }

    /// Deletes the file when done, whatever happens: recordings don't pile up.
    /// `video`: the sound pulled out of a saved video (🎬); the server checks it's 1:30 or less.
    @MainActor
    static func transcribe(_ file: URL, video: Bool = false) async throws -> String {
        defer { try? FileManager.default.removeItem(at: file) }
        guard let config = SyncService.shared.config else { throw TranscribeError.notConnected }

        var components = URLComponents(
            url: config.baseURL.appendingPathComponent("v1/transcribe"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "engine", value: Engine.current.rawValue)]
        // Friends' names, so voice spells "Hasbanny" right.
        let names = Friends.shared.friends.compactMap(\.name).prefix(30).joined(separator: ",")
        if !names.isEmpty { components?.queryItems?.append(URLQueryItem(name: "names", value: names)) }
        if video { components?.queryItems?.append(URLQueryItem(name: "video", value: "1")) }
        guard let url = components?.url else { throw TranscribeError.notConnected }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = video ? 90 : 60
        request.setValue("audio/mp4", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        let audio = try Data(contentsOf: file)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.upload(for: request, from: audio)
        } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(error.code) {
            throw TranscribeError.offline
        } catch is URLError {
            throw TranscribeError.notConnected  // timed out, can't connect: never the iPhone's wording
        }

        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let body = try? JSONDecoder().decode(ErrorBody.self, from: data)
            let reason = body?.error ?? "HTTP \(code)"
            switch reason {
            case "voice_not_configured": throw TranscribeError.notConfigured
            case "video_too_long": throw TranscribeError.videoTooLong(seconds: body?.seconds ?? 0)
            case "audio_too_short": throw TranscribeError.nothingHeard
            default: throw TranscribeError.failed(reason)
            }
        }
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else {
            throw TranscribeError.failed("unexpected reply")
        }
        let text = decoded.text
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw TranscribeError.nothingHeard }
        return text
    }
}

import Foundation

/// 🎬 Video to instructions: the pure parts (the 1:30 limit, which frames to read, and
/// turning each frame's words into one tidy block). Unit-tested; VideoReader does the reading.
enum VideoText {
    /// Videos can be up to 1:30. The server checks the sound again (backend/src/transcribe.ts).
    static let maxSeconds: Double = 90
    /// About this many frames are read for words, however long the video is.
    static let framesToRead = 60
    /// Frames sent along to the AI, so it can see the dish or the exercise.
    static let framesToSend = 3
    /// What the server takes for the words on screen (and for what's said).
    static let maxCharacters = 6000

    /// Over 1:30 once rounded to the second, the way Photos shows it: 1:30.4 is fine.
    static func isTooLong(_ seconds: Double) -> Bool {
        seconds.rounded() > maxSeconds
    }

    /// "0:52", "2:14", "1:30".
    static func length(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }

    static func tooLongMessage(seconds: Double) -> String {
        let shown = seconds > 0 ? "This video is \(length(seconds)). " : "This video is too long. "
        return shown + "Videos can be up to 1:30. Trim it in Photos (Edit, then drag the ends), then pick it again."
    }

    /// My message in the chat: "🎬 Video · 0:52", then anything I added.
    static func bubble(seconds: Double, note: String) -> String {
        let label = "🎬 Video · \(length(seconds))"
        return note.isEmpty ? label : "\(label)\n\(note)"
    }

    /// When to read words: evenly through the video, at least a second apart.
    static func readTimes(seconds: Double) -> [Double] {
        guard seconds > 0 else { return [] }
        let step = max(1, seconds / Double(framesToRead))
        return stride(from: min(0.5, seconds / 2), to: seconds, by: step).map { $0 }
    }

    /// The frames that go along: near the start, the middle and the end.
    static func sendTimes(seconds: Double) -> [Double] {
        guard seconds > 0 else { return [] }
        return [0.15, 0.5, 0.85].prefix(framesToSend).map { seconds * $0 }
    }

    /// Each frame's lines → one block, in the order they first showed up. A caption stays
    /// on screen for several frames, so the same line (any case, any spacing) is kept once.
    /// Bits with no letters or numbers ("|", "•") are dropped.
    static func merge(_ frames: [[String]], limit: Int = maxCharacters) -> String {
        var seen: Set<String> = []
        var kept: [String] = []
        var used = 0
        for line in frames.joined() {
            let clean = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let key = String(clean.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
            guard key.count >= 2, !seen.contains(key) else { continue }
            guard used + clean.count + 1 <= limit else { break }
            seen.insert(key)
            kept.append(clean)
            used += clean.count + 1
        }
        return kept.joined(separator: "\n")
    }
}

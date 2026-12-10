import AVFoundation
import Observation
import Speech

/// Holding the wait. button: records (for the usual transcription, which handles
/// Spanglish best) and shows the words live from Apple's on-device recognizer, only as a
/// preview. If speech recognition is off, it still records; the bubble just says
/// "Listening…".
@MainActor
@Observable
final class HoldToTalk {
    static let shared = HoldToTalk()

    private(set) var isRecording = false
    /// What it's heard so far (a preview; the real text comes after).
    private(set) var preview = ""
    /// 0...1, for the little bars.
    private(set) var level: Float = 0

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var file: AVAudioFile?
    @ObservationIgnored private var url: URL?
    @ObservationIgnored private var started: Date?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?

    nonisolated init() {}

    /// Sets the microphone up ahead of time (no sound changes, nothing recorded), so a
    /// hold starts listening right away.
    func prepare() {
        try? AVAudioSession.sharedInstance().setCategory(
            .playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
    }

    /// Starts listening. False if the mic isn't allowed or can't start.
    func start() async -> Bool {
        guard !isRecording else { return true }
        guard await AVAudioApplication.requestRecordPermission() else { return false }
        let speechAllowed = await Self.speechPermission()

        do {
            let session = AVAudioSession.sharedInstance()
            if session.category != .playAndRecord {
                try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            }
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 else { throw CocoaError(.fileWriteUnknown) }

            let url = FileManager.default.temporaryDirectory.appendingPathComponent("hold-\(UUID().uuidString).m4a")
            let file = try AVAudioFile(
                forWriting: url,
                settings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: format.sampleRate,
                    AVNumberOfChannelsKey: format.channelCount,
                    AVEncoderBitRateKey: 48_000,
                ],
                commonFormat: format.commonFormat, interleaved: format.isInterleaved)

            var request: SFSpeechAudioBufferRecognitionRequest?
            if speechAllowed, let recognizer = SFSpeechRecognizer(), recognizer.isAvailable {
                let made = SFSpeechAudioBufferRecognitionRequest()
                made.shouldReportPartialResults = true
                if recognizer.supportsOnDeviceRecognition { made.requiresOnDeviceRecognition = true }
                task = recognizer.recognitionTask(with: made) { [weak self] result, _ in
                    guard let text = result?.bestTranscription.formattedString else { return }
                    Task { @MainActor in self?.preview = text }
                }
                request = made
            }

            let speech = request
            input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in
                try? file.write(from: buffer)
                speech?.append(buffer)
                let level = Self.level(of: buffer)
                Task { @MainActor in self?.level = level }
            }
            engine.prepare()
            try engine.start()

            self.engine = engine
            self.file = file
            self.url = url
            self.request = request
            started = Date()
            preview = ""
            isRecording = true
            return true
        } catch {
            print("wait.: couldn't start hold-to-talk: \(error)")
            finish()
            return false
        }
    }

    /// Stops and hands back the recording, or nil if it was too short to be anything.
    func stop() -> URL? {
        guard isRecording else { return nil }
        let duration = Date().timeIntervalSince(started ?? Date())
        let url = self.url
        finish()
        guard let url, duration >= 0.6 else {
            if let url { try? FileManager.default.removeItem(at: url) }
            return nil
        }
        return url
    }

    func cancel() {
        let url = self.url
        finish()
        if let url { try? FileManager.default.removeItem(at: url) }
    }

    private func finish() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        request?.endAudio()
        task?.cancel()
        engine = nil
        file = nil  // closes the file
        request = nil
        task = nil
        url = nil
        isRecording = false
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private nonisolated static func speechPermission() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .notDetermined:
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
            }
        default: return false
        }
    }

    private nonisolated static func level(of buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
        let rms = (sum / Float(buffer.frameLength)).squareRoot()
        return min(1, rms * 12)
    }
}

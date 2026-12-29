import AVFoundation
import Observation

/// Records a voice note to a small .m4a (mono AAC, 16 kHz: speech quality,
/// about 4 KB a second). Tap to start, tap to stop.
@MainActor
@Observable
final class VoiceRecorder {
    enum State: Equatable { case idle, recording, denied, failed }

    nonisolated static let maxDuration: TimeInterval = 180
    /// The evening debrief: room to ramble.
    nonisolated static let debriefDuration: TimeInterval = 300

    /// Turning the audio session on and off can take a moment, so it happens here, in
    /// order, instead of holding up the screen.
    private nonisolated static let audioQueue = DispatchQueue(label: "wait.audio-session")

    private(set) var state: State = .idle
    /// 0...1, for the little level meter.
    private(set) var level: Float = 0
    private(set) var elapsed: TimeInterval = 0
    /// Set when the recording stopped by itself (time limit, or a phone call).
    private(set) var stoppedOnItsOwn = false
    /// A phone call (or Siri, or an alarm) took the mic: it stopped because of that, not the time limit.
    private(set) var wasInterrupted = false
    @ObservationIgnored private var interruptions: NSObjectProtocol?

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var file: URL?

    var isRecording: Bool { state == .recording }

    /// SwiftUI creates @State values off the main actor.
    nonisolated init() {}

    /// Asks for the mic the first time. Returns false if I said no or it can't record.
    @discardableResult
    func start(maxDuration: TimeInterval = VoiceRecorder.maxDuration) async -> Bool {
        guard state != .recording else { return true }
        guard await AVAudioApplication.requestRecordPermission() else {
            state = .denied
            return false
        }
        do {
            try await Self.activateSession()

            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("voice-\(UUID().uuidString).m4a")
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 32_000,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
            ])
            recorder.isMeteringEnabled = true
            guard recorder.record(forDuration: maxDuration) else { throw CocoaError(.fileWriteUnknown) }

            self.recorder = recorder
            file = url
            elapsed = 0
            level = 0
            stoppedOnItsOwn = false
            wasInterrupted = false
            interruptions = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
            ) { [weak self] note in
                let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                    .flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .began
                guard began else { return }
                MainActor.assumeIsolated { self?.wasInterrupted = true }
            }
            state = .recording
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            return true
        } catch {
            print("wait.: couldn't start recording: \(error)")
            cleanUp(deleting: true)
            state = .failed
            return false
        }
    }

    /// Stops and hands back the file, or nil if it was too short to be anything.
    func stop() -> URL? {
        guard state == .recording, let recorder else { return nil }
        let duration = recorder.currentTime
        recorder.stop()
        let url = file
        cleanUp(deleting: false)
        state = .idle
        guard let url, duration >= 0.7 || stoppedOnItsOwn else {
            if let url { try? FileManager.default.removeItem(at: url) }
            return nil
        }
        return url
    }

    /// Stops and throws the recording away.
    func cancel() {
        recorder?.stop()
        cleanUp(deleting: true)
        if state == .recording { state = .idle }
    }

    private func tick() {
        guard let recorder else { return }
        if !recorder.isRecording {
            // Hit the time limit or got interrupted: the view sees this and finishes up.
            stoppedOnItsOwn = true
            timer?.invalidate()
            timer = nil
            return
        }
        recorder.updateMeters()
        let power = recorder.averagePower(forChannel: 0)  // -160 (silence) ... 0 dB
        level = max(0, min(1, (power + 50) / 50))
        elapsed = recorder.currentTime
    }

    private func cleanUp(deleting: Bool) {
        timer?.invalidate()
        timer = nil
        if let interruptions { NotificationCenter.default.removeObserver(interruptions) }
        interruptions = nil
        recorder = nil
        if deleting, let file { try? FileManager.default.removeItem(at: file) }
        file = nil
        Self.audioQueue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private nonisolated static func activateSession() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            audioQueue.async {
                do {
                    let session = AVAudioSession.sharedInstance()
                    try session.setCategory(.record, mode: .default)
                    try session.setActive(true)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

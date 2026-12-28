import AVFoundation
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers
import Vision

/// 🎬 Video to instructions: a video I saved or screen recorded (up to 1:30) becomes a
/// recipe, a workout or plans. The video itself never leaves the phone: the phone reads
/// the words on screen (Apple's text reader) and pulls out the sound, which the backend
/// writes down like a voice note and throws away. The AI gets that text and 3 frames.
/// wait. deletes its copy of the video as soon as it's read. Limits: see VideoText.
enum VideoReader {
    enum ReadError: LocalizedError {
        case unreadable
        case nothingFound

        var errorDescription: String? {
            switch self {
            case .unreadable: return "I couldn't open that video. Try another one?"
            case .nothingFound: return "I couldn't hear or read anything in this video."
            }
        }
    }

    /// Temporary copies are named this way, so leftovers can be found and deleted.
    static let filePrefix = "wait-video-"

    /// Its length and first frame, for the chip above the box. Deletes it if it can't be read.
    static func prepare(_ url: URL) async throws -> PendingVideo {
        let asset = AVURLAsset(url: url)
        let seconds = (try? await asset.load(.duration).seconds) ?? 0
        guard seconds.isFinite, seconds > 0 else {
            try? FileManager.default.removeItem(at: url)
            throw ReadError.unreadable
        }
        let first = try? await frame(url, at: min(0.5, seconds / 2), maxSide: 480)
        let thumbnail = first.map { UIImage(cgImage: $0) } ?? UIImage(systemName: "film") ?? UIImage()
        return PendingVideo(url: url, seconds: seconds, thumbnail: thumbnail)
    }

    /// Reads it: what's said (sent as sound only) and what's shown, plus the frames that go
    /// along. The copy on the phone is deleted when done, whatever happens.
    @MainActor
    static func read(_ video: PendingVideo) async throws -> (CaptureService.SharedVideo, [CaptureImage]) {
        defer { try? FileManager.default.removeItem(at: video.url) }
        guard !VideoText.isTooLong(video.seconds) else { throw TranscribeService.TranscribeError.videoTooLong(seconds: Int(video.seconds.rounded())) }
        async let shown = onScreen(video.url, seconds: video.seconds)
        async let frames = keyFrames(video.url, seconds: video.seconds)
        let said = try await self.said(video.url)
        let (onScreen, images) = await (shown, frames)
        if said.isEmpty && onScreen.isEmpty && images.isEmpty { throw ReadError.nothingFound }
        return (CaptureService.SharedVideo(seconds: video.seconds, said: String(said.prefix(VideoText.maxCharacters)), onScreen: onScreen), images)
    }

    /// Deletes copies left behind (the app closed before one was sent).
    static func removeLeftovers() {
        let folder = FileManager.default.temporaryDirectory
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(filePrefix) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    static func remove(_ video: PendingVideo) {
        try? FileManager.default.removeItem(at: video.url)
    }

    // MARK: - Reading

    /// The sound alone, as .m4a, written down by the backend (which checks it's 1:30 or less).
    /// No sound, or nothing said: "".
    @MainActor
    private static func said(_ url: URL) async throws -> String {
        let asset = AVURLAsset(url: url)
        let tracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        guard !tracks.isEmpty,
              let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { return "" }
        let sound = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(filePrefix)sound-\(UUID().uuidString).m4a")
        do {
            try await export.export(to: sound, as: .m4a)
        } catch {
            try? FileManager.default.removeItem(at: sound)
            return ""
        }
        do {
            return try await TranscribeService.transcribe(sound, video: true)  // deletes the file
        } catch TranscribeService.TranscribeError.nothingHeard {
            return ""
        }
    }

    /// The words on screen: about one frame a second, read top to bottom, each caption once.
    private static func onScreen(_ url: URL, seconds: Double) async -> String {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        let tolerance = CMTime(seconds: 0.4, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        let times = VideoText.readTimes(seconds: seconds).map { CMTime(seconds: $0, preferredTimescale: 600) }
        var frames: [[String]] = []
        for await result in generator.images(for: times) {
            if case .success(_, let image, _) = result { frames.append(lines(in: image)) }
        }
        return VideoText.merge(frames)
    }

    /// Apple's text reader, set for English and Spanish.
    private static func lines(in image: CGImage) -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US", "es-ES"]
        request.usesLanguageCorrection = true
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            return []
        }
        // Vision measures from the bottom, so the top line has the biggest y.
        return (request.results ?? [])
            .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            .compactMap { $0.topCandidates(1).first }
            .filter { $0.confidence >= 0.4 }
            .map(\.string)
    }

    /// Near the start, the middle and the end, shrunk like any photo I share.
    private static func keyFrames(_ url: URL, seconds: Double) async -> [CaptureImage] {
        var images: [CaptureImage] = []
        for time in VideoText.sendTimes(seconds: seconds) {
            if let frame = try? await frame(url, at: time, maxSide: CaptureImage.maxSide),
               let image = CaptureImage(UIImage(cgImage: frame)) {
                images.append(image)
            }
        }
        return images
    }

    private static func frame(_ url: URL, at seconds: Double, maxSide: CGFloat) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxSide, height: maxSide)
        return try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
    }
}

/// A video picked in the chat, waiting above the box to be sent.
struct PendingVideo: Identifiable, Equatable {
    let id = UUID()
    /// wait.'s own temporary copy, deleted once it's read (or removed).
    let url: URL
    let seconds: Double
    let thumbnail: UIImage

    static func == (lhs: PendingVideo, rhs: PendingVideo) -> Bool { lhs.id == rhs.id }
}

/// What Photos hands over: copied into wait.'s temporary folder, since Photos' own file
/// goes away once the picker is done with it.
struct PickedVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(VideoReader.filePrefix)\(UUID().uuidString)")
                .appendingPathExtension(ext)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedVideo(url: copy)
        }
    }
}

/// "▶ Video 0:52 ✕" above the box.
struct VideoChip: View {
    let video: PendingVideo
    let removable: Bool
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(uiImage: video.thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 44, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.caption)
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Video")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    Text(VideoText.length(video.seconds))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Video, \(VideoText.length(video.seconds))")
            if removable {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Theme.secondaryText)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Remove video")
            }
        }
        .padding(6)
        .padding(.trailing, 4)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.outline))
    }
}

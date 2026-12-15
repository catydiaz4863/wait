import SwiftUI
import UIKit

/// A photo or screenshot I'm sharing with a capture, already shrunk for sending.
struct CaptureImage: Identifiable, Equatable {
    let id = UUID()
    /// For the little preview.
    let thumbnail: UIImage
    /// What gets sent: a JPEG, at most `maxSide` pixels on its long side.
    let jpeg: Data

    /// Claude reads images up to about this size; bigger only costs more.
    static let maxSide: CGFloat = 1568
    static let maxCount = 3

    init?(_ image: UIImage) {
        guard let jpeg = Self.prepared(image) else { return nil }
        self.jpeg = jpeg
        thumbnail = Self.resized(image, maxSide: 240)
    }

    init?(data: Data) {
        guard let image = UIImage(data: data) else { return nil }
        self.init(image)
    }

    static func == (lhs: CaptureImage, rhs: CaptureImage) -> Bool { lhs.id == rhs.id }

    /// Shrinks and re-encodes (HEIC, PNG, anything → JPEG; also drops location metadata).
    static func prepared(_ image: UIImage, quality: CGFloat = 0.8) -> Data? {
        resized(image, maxSide: maxSide).jpegData(compressionQuality: quality)
    }

    static func resized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height, 1))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))  // also applies the photo's rotation
        }
    }
}

/// The system camera, for a flyer on a wall (or, facing me, for my picture).
struct CameraPicker: UIViewControllerRepresentable {
    var front = false
    let onPick: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        if front, UIImagePickerController.isCameraDeviceAvailable(.front) { picker.cameraDevice = .front }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraPicker

        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage { parent.onPick(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

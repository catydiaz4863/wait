import Observation
import UIKit

/// Profile pictures: mine and my friends'. Optional; each is a small JPEG, made small
/// on this phone before it goes anywhere. Kept in Caches by version, so a picture is
/// fetched once, and deleted from here when someone stops being a friend or I sign out.
@MainActor
@Observable
final class Pictures {
    static let shared = Pictures()

    /// Friend id (or "me") → their picture.
    private(set) var images: [String: UIImage] = [:]

    /// The longest side, in pixels. Small enough to stay well under the server's limit.
    nonisolated static let side: CGFloat = 256

    private static let revsKey = "pictureRevs"
    private var revs: [String: Int]
    private var loading: Set<String> = []
    private let folder: URL

    init() {
        // Shared with the notification helper, so a friend's notification can show their face.
        folder = FriendFace.folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Where they used to be: gone, they're fetched again into the shared folder.
        let old = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("pictures", isDirectory: true)
        if old != folder { try? FileManager.default.removeItem(at: old) }
        revs = (UserDefaults.standard.dictionary(forKey: Self.revsKey) as? [String: Int]) ?? [:]
        for id in revs.keys {
            if let image = UIImage(contentsOfFile: file(id).path) { images[id] = image }
        }
    }

    /// A friend's picture, or mine: mine is kept as "me", but challenges, lists and comments
    /// ask by my account id.
    func image(for id: String) -> UIImage? {
        images[id] ?? (id == Account.shared.accountId ? images["me"] : nil)
    }

    /// The latest versions from the friends list: fetches what changed, drops who's gone.
    func update(revs latest: [String: Int]) async {
        for id in revs.keys where latest[id] == nil { forget(id) }
        for (id, rev) in latest {
            if rev == 0 {
                if revs[id] != nil { forget(id) }
                continue
            }
            guard revs[id] != rev || images[id] == nil, !loading.contains(id) else { continue }
            loading.insert(id)
            defer { loading.remove(id) }
            guard let answer = await Friends.shared.picture(of: id) else { continue }  // try again next time
            if let data = answer, let image = UIImage(data: data) {
                try? data.write(to: file(id), options: .atomic)
                images[id] = image
                revs[id] = rev
            } else {
                forget(id)
            }
            save()
        }
    }

    /// Sets my picture (nil takes it off), here and for friends.
    func setMine(_ image: UIImage?) async throws {
        guard let image else {
            try await Friends.shared.setPicture(nil)
            forget("me")
            return
        }
        guard let data = Self.jpeg(image) else { return }
        try await Friends.shared.setPicture(data)
        try? data.write(to: file("me"), options: .atomic)
        images["me"] = UIImage(data: data)
        revs["me"] = Friends.shared.myPictureRev
        save()
    }

    func forget(_ id: String) {
        images[id] = nil
        revs[id] = nil
        try? FileManager.default.removeItem(at: file(id))
        save()
    }

    func forgetAll() {
        for id in Array(revs.keys) + Array(images.keys) { forget(id) }
    }

    /// Square, centered, 256 px, as a JPEG under ~60 KB.
    nonisolated static func jpeg(_ image: UIImage) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let crop = min(size.width, size.height)
        let scale = side / crop
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let square = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.draw(in: CGRect(
                x: -(size.width - crop) / 2 * scale, y: -(size.height - crop) / 2 * scale,
                width: size.width * scale, height: size.height * scale))
        }
        for quality in [0.75, 0.6, 0.45, 0.3] {
            if let data = square.jpegData(compressionQuality: quality), data.count < 60_000 { return data }
        }
        return nil
    }

    private func file(_ id: String) -> URL { FriendFace.file(id) }

    private func save() {
        UserDefaults.standard.set(revs, forKey: Self.revsKey)
    }
}

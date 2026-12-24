import ImageIO
import UIKit

/// 🖼 Pictures on list things (64), kept on this phone only. Each photo is a JPEG in
/// Application Support/ListPhotos, named by a random id that the entry keeps. Photos are
/// made smaller and re-encoded before they're saved, which also drops the hidden location
/// and every other detail the camera wrote. Nothing here goes over the network.
enum ListPhotos {
    /// Big enough to fill an iPhone screen, small enough to be about 300 KB.
    static let maxSide: CGFloat = 1600
    static let quality: CGFloat = 0.7
    /// A deleted thing's photo stays a day, so Undo can bring it back.
    static let keepDeleted: TimeInterval = 24 * 60 * 60

    // MARK: Files

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("ListPhotos", isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        return folder
    }

    /// Only ids this app made: letters, digits and dashes, so a synced name can't point anywhere else.
    static func isValid(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
    }

    static func url(_ id: String) -> URL? {
        isValid(id) ? folder.appendingPathComponent("\(id).jpg") : nil
    }

    /// The photo is on this phone (not just its name, synced from another one).
    static func isHere(_ id: String?) -> Bool {
        guard let id, let url = url(id) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// Saves a picture: smaller, re-encoded, no location. Returns its id.
    static func save(_ image: UIImage) -> String? {
        let resized = CaptureImage.resized(image, maxSide: maxSide)
        guard let jpeg = resized.jpegData(compressionQuality: quality) else { return nil }
        return save(jpeg: jpeg)
    }

    /// Saves a JPEG that's already been made small and clean (a chat picture, CaptureImage).
    static func save(jpeg: Data) -> String? {
        let id = UUID().uuidString
        guard let url = url(id) else { return nil }
        do {
            try jpeg.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return id
        } catch {
            return nil
        }
    }

    static func remove(_ id: String?) {
        guard let id, let url = url(id) else { return }
        try? FileManager.default.removeItem(at: url)
        cache.removeObject(forKey: id as NSString)
        thumbs.removeAllObjects()
    }

    // MARK: Reading

    private static let cache = NSCache<NSString, UIImage>()
    private static let thumbs = NSCache<NSString, UIImage>()

    static func image(_ id: String?) -> UIImage? {
        guard let id, let url = url(id) else { return nil }
        if let hit = cache.object(forKey: id as NSString) { return hit }
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(image, forKey: id as NSString)
        return image
    }

    /// A small copy for a row or the grid, read straight at that size (fast, little memory).
    static func thumbnail(_ id: String?, side: CGFloat) -> UIImage? {
        guard let id, let url = url(id) else { return nil }
        let pixels = Int(side * 3)
        let key = "\(id)-\(pixels)" as NSString
        if let hit = thumbs.object(forKey: key) { return hit }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let thumb = UIImage(cgImage: cg)
        thumbs.setObject(thumb, forKey: key)
        return thumb
    }

    // MARK: Tidying

    /// The photos still wanted: things that are on a list, or were deleted less than a day ago.
    static func kept(_ entries: [ListEntry], now: Date = Date()) -> Set<String> {
        Set(entries.compactMap { entry in
            guard let photo = entry.photo else { return nil }
            if let gone = entry.deletedAt, now.timeIntervalSince(gone) > keepDeleted { return nil }
            return photo
        })
    }

    /// Deletes photo files nothing uses anymore, so nothing hangs around.
    static func sweep(keeping ids: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "jpg" {
            let id = file.deletingPathExtension().lastPathComponent
            if !ids.contains(id) { try? FileManager.default.removeItem(at: file) }
        }
    }

    // MARK: Chat (64.6)

    /// Which picture goes on which new thing: one thing gets the first picture; the same
    /// number of things and pictures go in order. Anything else is unclear, so none.
    static func pairs(images: Int, added: [Int]) -> [(entry: Int, image: Int)] {
        guard images > 0, !added.isEmpty else { return [] }
        if added.count == 1 { return [(added[0], 0)] }
        guard added.count == images else { return [] }
        return added.enumerated().map { ($0.element, $0.offset) }
    }

    /// A picture sent in the chat stays on what it added, when that list has 🖼 Pictures on.
    /// The AI read it once; the picture itself is kept on this phone.
    static func attach(_ jpegs: [Data], to result: inout CaptureResult, save: (Data) -> String? = { save(jpeg: $0) }) {
        let added = result.listChanges.indices.filter {
            result.listChanges[$0].kind == .added && result.listChanges[$0].list.features.photos
                && result.listChanges[$0].after.photo == nil
        }
        for pair in pairs(images: jpegs.count, added: added) {
            if let id = save(jpegs[pair.image]) { result.listChanges[pair.entry].after.photo = id }
        }
    }
}

/// Rows or a grid (64.3), remembered for each list on this phone.
enum ListLayout {
    private static func key(_ listId: String) -> String { "listGrid.\(listId)" }
    static func isGrid(_ listId: String) -> Bool { UserDefaults.standard.bool(forKey: key(listId)) }
    static func setGrid(_ listId: String, _ grid: Bool) {
        if grid { UserDefaults.standard.set(true, forKey: key(listId)) } else { UserDefaults.standard.removeObject(forKey: key(listId)) }
    }
}

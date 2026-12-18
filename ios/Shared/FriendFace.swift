import UIKit

/// A friend's face, the same in the app and on the lock screen: their picture if they
/// show one, or their first letter on a color picked from their id.
enum FriendFace {
    /// Pictures live where the app and its notification helper can both read them,
    /// on this phone only.
    static var folder: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WaitWidgetData.appGroup)?
            .appendingPathComponent("Library/Caches", isDirectory: true)
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("pictures", isDirectory: true)
    }

    static func file(_ id: String) -> URL {
        // Ids are server-made; keep the file name to safe letters anyway.
        folder.appendingPathComponent(String(id.filter { $0.isLetter || $0.isNumber || $0 == "-" }.prefix(64)) + ".jpg")
    }

    /// Bright and never from a theme (40.2), so a friend's color stands out next to mine.
    /// White letters stay readable on each.
    static let colors: [UIColor] = [
        UIColor(red: 0.05, green: 0.65, blue: 0.63, alpha: 1), // teal
        UIColor(red: 0.98, green: 0.45, blue: 0.09, alpha: 1), // orange
        UIColor(red: 0.40, green: 0.64, blue: 0.05, alpha: 1), // green
        UIColor(red: 0.18, green: 0.50, blue: 0.93, alpha: 1), // blue
        UIColor(red: 0.88, green: 0.27, blue: 0.48, alpha: 1), // pink
        UIColor(red: 0.49, green: 0.36, blue: 0.90, alpha: 1), // violet
        UIColor(red: 0.85, green: 0.60, blue: 0.02, alpha: 1), // gold
        UIColor(red: 0.90, green: 0.28, blue: 0.30, alpha: 1), // red
    ]

    static func index(for id: String) -> Int {
        id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % colors.count
    }

    static func color(for id: String) -> UIColor { colors[index(for: id)] }

    /// A color each for several friends shown together: their own, or the next free one
    /// when two would match, so nobody on screen looks alike.
    static func colors(for ids: [String]) -> [String: UIColor] {
        var taken = Set<Int>()
        var out: [String: UIColor] = [:]
        for id in ids where out[id] == nil {
            var index = index(for: id)
            if taken.count < colors.count {
                while taken.contains(index) { index = (index + 1) % colors.count }
            }
            taken.insert(index)
            out[id] = colors[index]
        }
        return out
    }

    static func initial(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespaces).first ?? "?").uppercased()
    }

    /// Their picture as saved, or their letter drawn on their color.
    static func imageData(id: String, name: String, side: CGFloat = 256) -> Data? {
        if let saved = try? Data(contentsOf: file(id)), UIImage(data: saved) != nil { return saved }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        let image = UIGraphicsImageRenderer(size: rect.size, format: format).image { _ in
            color(for: id).setFill()
            UIBezierPath(ovalIn: rect).fill()
            let text = initial(name) as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: side * 0.44, weight: .bold),
                .foregroundColor: UIColor.white,
            ]
            let size = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), withAttributes: attributes)
        }
        return image.pngData()
    }
}

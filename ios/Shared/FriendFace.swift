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

    static let colors: [UIColor] = [
        UIColor(red: 0.79, green: 0.64, blue: 0.15, alpha: 1), UIColor(red: 0.62, green: 0.37, blue: 0.42, alpha: 1),
        UIColor(red: 0.31, green: 0.53, blue: 0.45, alpha: 1), UIColor(red: 0.36, green: 0.45, blue: 0.70, alpha: 1),
        UIColor(red: 0.72, green: 0.45, blue: 0.27, alpha: 1), UIColor(red: 0.52, green: 0.40, blue: 0.66, alpha: 1),
    ]

    static func color(for id: String) -> UIColor {
        colors[id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % colors.count]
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

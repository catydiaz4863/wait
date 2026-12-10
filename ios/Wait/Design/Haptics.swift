import UIKit

enum Haptics {
    /// Completing something. The tiny reward.
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func tap() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// A finger landing on something that reacts to holding.
    static func press() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7)
    }

    /// Something just started (listening).
    static func start() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}

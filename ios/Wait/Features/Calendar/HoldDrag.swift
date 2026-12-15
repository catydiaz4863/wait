import SwiftUI
import UIKit

/// Hold, then drag (moving events, drawing new ones). A real iPhone long press: until it
/// fires, a swipe belongs to the scroll view, so the calendar scrolls normally. SwiftUI's
/// own long-press-then-drag keeps the finger to itself on iOS 18, and nothing scrolls.
struct HoldDrag: UIGestureRecognizerRepresentable {
    struct Value {
        /// Where the finger was when the hold fired, and where it is now.
        var startLocal: CGPoint
        var local: CGPoint
        var startGlobal: CGPoint
        var global: CGPoint

        var localTranslation: CGSize { CGSize(width: local.x - startLocal.x, height: local.y - startLocal.y) }
        var globalTranslation: CGSize { CGSize(width: global.x - startGlobal.x, height: global.y - startGlobal.y) }
    }

    var duration: TimeInterval = 0.35
    /// The hold fired, and as the finger moves.
    let onChange: (Value) -> Void
    /// The finger lifted: the last value. Cancelled (a call came in, say): nil.
    let onEnd: (Value?) -> Void

    final class Coordinator {
        var startLocal: CGPoint = .zero
        var startGlobal: CGPoint = .zero
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = duration
        recognizer.allowableMovement = 10
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let local = context.converter.localLocation
        let global = context.converter.location(in: .global)
        let coordinator = context.coordinator
        if recognizer.state == .began {
            coordinator.startLocal = local
            coordinator.startGlobal = global
        }
        let value = Value(startLocal: coordinator.startLocal, local: local,
                          startGlobal: coordinator.startGlobal, global: global)
        switch recognizer.state {
        case .began, .changed: onChange(value)
        case .ended: onEnd(value)
        case .cancelled, .failed: onEnd(nil)
        default: break
        }
    }
}

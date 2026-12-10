import SwiftUI

/// The things the first-look tour points at. Each reports where it is on screen, so
/// the tour's spotlight lands on the real thing, whatever the phone's size.
enum TourTarget: Hashable {
    case waitButton, topCard, you, calendarHeader
}

@Observable
final class TourFrames {
    static let shared = TourFrames()
    /// Where each target is, in screen points.
    var frames: [TourTarget: CGRect] = [:]

    nonisolated init() {}
}

extension View {
    /// Marks this view as something the tour can point at.
    func tourTarget(_ target: TourTarget) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            // Only while the tour can still show: no work while scrolling after that.
            guard !UserDefaults.standard.bool(forKey: FirstLookView.seenKey),
                  TourFrames.shared.frames[target] != frame else { return }
            TourFrames.shared.frames[target] = frame
        }
    }
}

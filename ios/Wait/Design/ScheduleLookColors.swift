import SwiftUI

/// The theme colors behind each schedule look (38.8).
extension ScheduleLook {
    /// The block's fill.
    var fill: Color {
        switch self {
        case .bold: Theme.text  // the darkest color of a light theme, the brightest of a dark one
        case .strong: Theme.primary
        case .bright: Theme.primary.mix(with: Theme.background, by: 0.3)
        case .contrast: Theme.complementary
        case .soft: Theme.primarySoft
        }
    }

    /// Words on the block.
    var ink: Color {
        switch self {
        case .bold: Theme.background
        case .strong, .bright: Theme.onPrimary
        case .contrast: Theme.onComplementary
        case .soft: Theme.onPrimarySoft
        }
    }

    /// The stripe down the side of a soft block.
    var stripe: Color { self == .soft ? Theme.primary : fill }
}

/// A schedule's stretch of time as a block: solid with its words, or soft with a stripe.
struct ScheduleBlockShape: View {
    let look: ScheduleLook
    var title: String = ""
    var detail: String = ""
    var showsWords = true

    var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(look.fill)
            .overlay(alignment: .leading) {
                if !look.isSolid {
                    UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 8)
                        .fill(look.stripe)
                        .frame(width: 4)
                }
            }
            .overlay(alignment: .topLeading) {
                if showsWords && !title.isEmpty {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.caption.weight(.bold))
                        if !detail.isEmpty { Text(detail).font(.caption2).opacity(0.9) }
                    }
                    .foregroundStyle(look.ink)
                    .lineLimit(1)
                    .padding(.horizontal, look.isSolid ? 6 : 8)
                    .padding(.top, 4)
                }
            }
            .shadow(color: look.isSolid ? .black.opacity(0.15) : .clear, radius: 3, y: 1)
    }
}

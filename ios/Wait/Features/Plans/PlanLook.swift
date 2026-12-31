import SwiftUI

/// The fun look for shared plans (34.17): the person's own theme, turned up. A banner in
/// the theme's deepest to lightest colors with a soft shine and sparkles, the plan's emoji
/// as a sticker, chunky rounded buttons and thick bars. No colors of its own.
enum PlanLook {
    /// The theme's swatches, darkest to lightest (white-ish ones left out).
    private static var swatches: [UInt32] {
        ThemeSettings.shared.choice.spec.swatches
            .filter { luminance($0) < 0.85 }
            .sorted { luminance($0) < luminance($1) }
    }

    /// Deep → primary → mid → light, for the banner.
    static var gradient: LinearGradient {
        let s = swatches
        let deep = s.first.map(Color.init(hex:)) ?? Theme.text
        let mid = s.count > 2 ? Color(hex: s[s.count / 2]) : Theme.primary
        let light = s.last.map(Color.init(hex:)) ?? Theme.primarySoft
        return LinearGradient(stops: [
            .init(color: deep, location: 0), .init(color: Theme.primary, location: 0.45),
            .init(color: mid, location: 0.75), .init(color: light, location: 1.1),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// For buttons and bars: primary into the middle swatch.
    static var buttonGradient: LinearGradient {
        let s = swatches
        let mid = s.count > 2 ? Color(hex: s[s.count / 2]) : Theme.primary
        return LinearGradient(colors: [Theme.primary, mid], startPoint: .leading, endPoint: .trailing)
    }

    static var barGradient: LinearGradient {
        let s = swatches
        let light = s.last.map(Color.init(hex:)) ?? Theme.primarySoft
        let mid = s.count > 2 ? Color(hex: s[s.count / 2]) : Theme.primary
        return LinearGradient(colors: [light, mid, Theme.primary], startPoint: .leading, endPoint: .trailing)
    }

    static var deep: Color { swatches.first.map(Color.init(hex:)) ?? Theme.text }

    private static func luminance(_ hex: UInt32) -> Double {
        func linear(_ shift: UInt32) -> Double {
            let v = Double((hex >> shift) & 0xFF) / 255
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    }
}

/// Little ✦ sparkles over the banner.
struct Sparkles: View {
    var body: some View {
        GeometryReader { geo in
            ForEach(Array(Self.spots.enumerated()), id: \.offset) { _, spot in
                Text("✦")
                    .font(.system(size: spot.size))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(color: .white.opacity(0.9), radius: 4)
                    .position(x: geo.size.width * spot.x, y: geo.size.height * spot.y)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static let spots: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [
        (0.04, 0.12, 12), (0.48, 0.16, 9), (0.74, 0.82, 14), (0.3, 0.88, 8),
    ]
}

/// The plan's banner: title, a line under it, and anything else (34.12, 34.13).
struct PlanHero<Extra: View>: View {
    let title: String
    let emoji: String
    let subtitle: String
    let extra: Extra

    init(title: String, emoji: String, subtitle: String, @ViewBuilder extra: () -> Extra = { EmptyView() }) {
        self.title = title
        self.emoji = emoji
        self.subtitle = subtitle
        self.extra = extra()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 26, weight: .black))
                .lineLimit(2)
                .padding(.trailing, 60)
            Text(subtitle)
                .font(.subheadline)
                .opacity(0.95)
            extra
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background {
            ZStack {
                PlanLook.gradient
                RadialGradient(colors: [.white.opacity(0.35), .clear], center: UnitPoint(x: 0.85, y: 0.15), startRadius: 0, endRadius: 140)
                Sparkles()
            }
        }
        .overlay(alignment: .topTrailing) {
            Text(emoji.isEmpty ? "🎉" : emoji)
                .font(.system(size: 50))
                .rotationEffect(.degrees(12))
                .shadow(color: .black.opacity(0.25), radius: 4, y: 3)
                .padding(10)
                .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A small pill on the banner: "⏳ 2 days left".
struct HeroPill: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.footnote.weight(.bold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.white.opacity(0.25), in: Capsule())
            .padding(.top, 8)
    }
}

/// The big, chunky main button.
struct FunButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .heavy))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background {
                ZStack {
                    PlanLook.buttonGradient
                    RadialGradient(colors: [.white.opacity(0.35), .clear], center: UnitPoint(x: 0.2, y: 0), startRadius: 0, endRadius: 120)
                }
            }
            .clipShape(Capsule())
            .background(Capsule().fill(PlanLook.deep).offset(y: configuration.isPressed ? 1 : 4))
            .offset(y: configuration.isPressed ? 3 : 0)
    }
}

/// A plain, quieter button next to the main one.
struct PlainPlanButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.border))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A white card on the plan's pages.
struct PlanCard<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                Text(title).font(.system(size: 17, weight: .heavy))
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// A choice in two (All at once / In rounds, Automatic / I'll move it along).
struct ChoiceTile: View {
    let icon: String
    let title: String
    let detail: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(icon).font(.title2)
                Text(title).font(.body.weight(.bold)).foregroundStyle(Theme.text)
                Text(detail).font(.caption).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(12)
            .background(selected ? Theme.primarySoft : Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(selected ? Theme.primary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A rounded pill: dark when picked.
struct PlanChip: View {
    let text: String
    var selected = false
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 13)
                .frame(height: 34)
                .foregroundStyle(selected ? Theme.onPrimary : Theme.text)
                .background(selected ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A small tag: "GUEST", "✨ LEADING", "ROUND 1".
struct PlanTag: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .heavy))
            .tracking(0.3)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(Theme.primary)
            .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 7))
    }
}

/// Overlapping faces, like WhatsApp's poll.
struct FaceStack: View {
    let people: [(id: String, name: String)]
    var size: CGFloat = 24
    var limit = 4

    var body: some View {
        HStack(spacing: -8) {
            ForEach(Array(people.prefix(limit).enumerated()), id: \.offset) { _, person in
                Avatar(name: person.name, id: person.id, size: size)
                    .overlay(Circle().stroke(Theme.surface, lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }
}

/// One option on a poll: a check circle, the label, faces and count, and a thick bar (34.12).
struct VoteRow: View {
    let label: String
    let faces: [(id: String, name: String)]
    let count: Int
    let top: Int
    let picked: Bool
    let leading: Bool
    var action: (() -> Void)?

    var body: some View {
        let row = VStack(spacing: 6) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().stroke(picked ? Theme.primary : Theme.border, lineWidth: 2)
                    if picked {
                        Circle().fill(Theme.primary)
                        Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.onPrimary)
                    }
                }
                .frame(width: 26, height: 26)
                Text(label).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.text)
                if leading { PlanTag(text: "✨ LEADING") }
                Spacer(minLength: 4)
                if !faces.isEmpty { FaceStack(people: faces) }
                Text("\(count)").font(.body.weight(.bold)).foregroundStyle(Theme.text).frame(minWidth: 16, alignment: .trailing)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.surfaceSecondary)
                    if count > 0 {
                        Capsule().fill(PlanLook.barGradient)
                            .frame(width: max(10, geo.size.width * CGFloat(count) / CGFloat(max(top, 1))))
                    }
                }
            }
            .frame(height: 10)
            .padding(.leading, 36)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(count) \(count == 1 ? "vote" : "votes")\(leading ? ", leading" : "")")
        .accessibilityAddTraits(picked ? .isSelected : [])

        if let action {
            Button(action: action) { row }.buttonStyle(.plain)
        } else {
            row
        }
    }
}

extension SharedPlan.Person {
    /// "Cat #1234" with the tag faded (O9), so two Cats on one plan can be told apart.
    var nameText: Text {
        guard let tag else { return Text(name) }
        return Text(name) + Text(" \(tag)").foregroundStyle(Theme.secondaryText.opacity(0.7))
    }
}

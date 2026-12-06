import SwiftUI

/// Settings → Look: the color theme and contrast.
struct ThemeSection: View {
    @Bindable private var settings = ThemeSettings.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Section {
            HStack(spacing: 0) {
                ForEach(Theme.Name.allCases) { name in
                    Button {
                        settings.choice = name
                        Haptics.light()
                    } label: {
                        swatch(name)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(name.label)
                    .accessibilityAddTraits(settings.choice == name ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
            Picker("Mode", selection: $settings.appearance) {
                ForEach(ThemeSettings.Appearance.allCases) { Text($0.label).tag($0) }
            }
            Toggle("More contrast", isOn: $settings.moreContrast)
        } header: {
            Text("Look")
        } footer: {
            Text("More contrast makes the soft colors lighter and the text and accents deeper. It also turns on by itself with iOS's Increase Contrast.")
        }
    }

    private func swatch(_ name: Theme.Name) -> some View {
        let palette = settings.moreContrast ? name.high : name.regular
        let tokens = scheme == .dark ? Theme.Tokens.dark(palette) : Theme.Tokens.light(palette, airy: settings.moreContrast)
        let selected = settings.choice == name
        return VStack(spacing: 6) {
            ZStack {
                Circle().fill(Color(UIColor(hex: tokens.background)))
                Circle().trim(from: 0, to: 0.5)
                    .fill(Color(UIColor(hex: palette.primary)))
                    .rotationEffect(.degrees(-45))
                    .padding(9)
                Circle().trim(from: 0.5, to: 1)
                    .fill(Color(UIColor(hex: palette.accent)))
                    .rotationEffect(.degrees(-45))
                    .padding(9)
            }
            .frame(width: 48, height: 48)
            .overlay(Circle().strokeBorder(selected ? Theme.accent : Theme.border, lineWidth: selected ? 3 : 1))
            Text(name.label)
                .font(.caption.weight(selected ? .bold : .regular))
                .foregroundStyle(selected ? Theme.text : Theme.secondaryText)
        }
    }
}

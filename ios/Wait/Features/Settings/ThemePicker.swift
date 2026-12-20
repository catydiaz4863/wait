import SwiftUI

/// Settings → Appearance: soft and bold themes, Regular or High contrast, Light / Dark / Auto,
/// and a small preview made of the app's own pieces.
struct ThemeSection: View {
    @Bindable private var settings = ThemeSettings.shared

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                group("Soft", Theme.Name.soft)
                group("Bold", Theme.Name.bold)
                    .padding(.top, 6)
            }
            .padding(.vertical, 6)

            Picker("Mode", selection: $settings.mode) {
                ForEach(Theme.Mode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.vertical, 4)

            Picker("Contrast", selection: $settings.contrast) {
                ForEach(Theme.Contrast.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.vertical, 4)

            ThemePreview()
                .padding(.vertical, 6)
        } header: {
            Text("Appearance")
        } footer: {
            Text("Auto follows your phone's light or dark setting. High contrast keeps your theme's colors, with stronger text, edges and selected states.")
        }
    }

    /// "SOFT" or "BOLD" (43.12), then its themes. The bold ones say NEW until one is picked.
    private func group(_ title: String, _ names: [Theme.Name]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.secondaryText)
                .accessibilityAddTraits(.isHeader)
            ForEach(names) { name in
                ThemeOption(name: name, isSelected: settings.choice == name,
                            isNew: name.isBold && !settings.choice.isBold) {
                    settings.choice = name
                    Haptics.light()
                }
            }
        }
    }
}

/// The home screen icon, in any theme's colors. Separate from the theme because iPhone
/// pops up "You have changed the icon" every time it changes.
struct AppIconSection: View {
    @State private var current = Theme.Name.roseGarden

    var body: some View {
        Section {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 5), spacing: 10) {
                ForEach(Theme.Name.allCases) { name in
                    Button {
                        current = name
                        Haptics.light()
                        Task { await AppIcon.set(name) }
                    } label: {
                        Image(name.iconPreview)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 52, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Theme.border, lineWidth: 0.5))
                            .padding(4)
                            .overlay(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .strokeBorder(current == name ? Theme.primary : .clear, lineWidth: 2.5))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name.label)
                    .accessibilityAddTraits(current == name ? .isSelected : [])
                }
            }
            .padding(.vertical, 8)
        } header: {
            Text("App icon")
        } footer: {
            Text("The icon on your home screen. iPhone will say it changed.")
        }
        .onAppear { current = AppIcon.current }
    }
}

/// One theme: its colors, its name and feel, and a check when it's on.
struct ThemeOption: View {
    let name: Theme.Name
    let isSelected: Bool
    /// 43.12: "NEW" next to the name.
    var isNew = false
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 12) {
                HStack(spacing: -7) {
                    ForEach(Array(name.spec.swatches.enumerated()), id: \.offset) { _, hex in
                        Circle()
                            .fill(Color(hex: hex))
                            .frame(width: 24, height: 24)
                            .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 2))
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(name.label)
                            .font(.body.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(Theme.text)
                        if isNew {
                            Text("NEW")
                                .font(.caption2.weight(.heavy))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Theme.primary, in: Capsule())
                                .foregroundStyle(Theme.onPrimary)
                        }
                    }
                    Text(name.spec.detail)
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Theme.primary : Theme.icon)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(isSelected ? Theme.surfaceSecondary : Theme.surface,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isSelected ? Theme.primary : Theme.border, lineWidth: isSelected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A slice of Home in the current theme: an Up next card, a timed row, chips and a button.
private struct ThemePreview: View {
    @State private var chip = "Plan"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("wait.")
                .font(Theme.wordmark(size: 20))
                .foregroundStyle(Theme.primary)

            HStack(spacing: 12) {
                Text("in 25 min")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.onComplementary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Theme.complementary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Coffee with Maya")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    Text("🛒 While you're there: oat milk")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.onComplementary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(Theme.complementarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 12) {
                Text("3:00 PM")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.primary)
                RoundedRectangle(cornerRadius: 2).fill(Theme.primarySoft).frame(width: 3, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dentist").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    Text("📍 Main St · Must").font(.caption).foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
                Image(systemName: "lock.fill").font(.caption).foregroundStyle(Theme.urgent)
            }

            ChipPicker(options: ["To-do", "Plan", "Waiting on"], selection: $chip, label: { $0 })

            Text("Save")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Theme.primary, in: Capsule())
                .foregroundStyle(Theme.onPrimary)
        }
        .padding(14)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.border))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of the selected theme")
    }
}

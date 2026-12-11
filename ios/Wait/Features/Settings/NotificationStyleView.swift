import SwiftUI

/// Settings → Notifications: Demure, Dynamic or Loud, then Customize.
struct NotificationStyleView: View {
    @State private var settings = NotificationSettings.current()
    private let store = ItemStore.shared

    var body: some View {
        Form {
            Section {
                ForEach(NotificationStyle.allCases) { style in
                    Button {
                        Haptics.tap()
                        settings.pick(style)
                    } label: {
                        HStack(spacing: 14) {
                            StylePreview(style: style)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(style.title).font(.body.weight(.bold)).foregroundStyle(Theme.text)
                                Text(style.tagline).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.primary)
                                Text(style.detail).font(.footnote).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer(minLength: 4)
                            if settings.style == style {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Theme.primary)
                            }
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(settings.style == style ? .isSelected : [])
                }
            } footer: {
                Text("Each style fills in Customize. Change any row there. “Keep reminding me” still works on any one thing.")
            }

            Section {
                NavigationLink {
                    NotificationCustomizeView(settings: $settings)
                } label: {
                    LabeledContent("Customize", value: settings.changes.isEmpty ? settings.style.title : "Changed")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: settings) { _, new in
            NotificationSettings.save(new)
            NotificationScheduler.shared.reschedule(items: store.items)
        }
    }
}

/// Each kind of thing: Quiet, Normal or Big card.
struct NotificationCustomizeView: View {
    @Binding var settings: NotificationSettings

    var body: some View {
        Form {
            Section("Things") {
                ForEach([NotificationGroup.must, .plan, .todo, .habit]) { group in row(group) }
            }
            Section {
                ForEach([NotificationGroup.brief, .sweep]) { group in row(group) }
            } header: {
                Text("Check-ins")
            } footer: {
                Text("Quiet: no sound, waits in your notification summary. Big card: stands out and gets through Focus.")
            }
            if !settings.changes.isEmpty {
                Section {
                    Button("Back to \(settings.style.title)") { settings.pick(settings.style) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Customize")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ group: NotificationGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(group.title).font(.body.weight(.semibold))
                Text(group.detail).font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            Picker(group.title, selection: Binding(
                get: { settings.level(for: group) },
                set: { settings.set($0, for: group) }
            )) {
                ForEach(NotificationLevel.allCases) { level in
                    Text(level.title).tag(level)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.vertical, 4)
    }
}

/// A tiny lock screen: how much stands out with each style.
private struct StylePreview: View {
    let style: NotificationStyle

    var body: some View {
        VStack(spacing: 4) {
            Spacer().frame(height: 6)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, big in
                RoundedRectangle(cornerRadius: big ? 6 : 4, style: .continuous)
                    .fill(.white.opacity(big ? 0.9 : 0.7))
                    .frame(height: big ? 24 : 10)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .frame(width: 52, height: 72)
        .background(
            LinearGradient(colors: [Theme.primary, Theme.primary.opacity(0.55)], startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityHidden(true)
    }

    private var rows: [Bool] {
        switch style {
        case .demure: return [false, false]
        case .dynamic: return [true, false, false]
        case .loud: return [true, true, false]
        }
    }
}

import SwiftUI

/// 🎁 What's new (50.1): full screen, the first time the app opens after an update.
struct WhatsNewView: View {
    let release: WhatsNew.Release
    /// Got it, Skip or Show me: closes it (the target, if Show me).
    let done: (WhatsNew.Target?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer()
                Button("Skip") { done(nil) }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    hero
                    ForEach(release.features) { feature in
                        card(feature)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)

            Button {
                done(nil)
            } label: {
                Text("Got it")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.onPrimary)
            }
            .buttonStyle(.plain)

            Text("See every update in Settings › What's new")
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(Theme.text)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("WHAT'S NEW")
                .font(.caption.weight(.heavy))
                .tracking(0.6)
                .opacity(0.9)
            Text(brand: "wait. just\ngot better ✨")
                .font(.system(size: 30, weight: .black))
                .fixedSize(horizontal: false, vertical: true)
            Text(Self.versionLine(date: release.date))
                .font(.footnote)
                .opacity(0.9)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            Text("🎁")
                .font(.system(size: 52))
                .rotationEffect(.degrees(12))
                .padding(12)
                .accessibilityHidden(true)
        }
        .background(
            LinearGradient(colors: [Color(red: 0.18, green: 0.16, blue: 0.37), Color(red: 0.71, green: 0.54, blue: 0.77),
                                    Color(red: 0.60, green: 0.38, blue: 0.51)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func card(_ feature: WhatsNew.Feature) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(feature.emoji)
                .font(.system(size: 28))
                .frame(width: 44, height: 44)
                .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(feature.title)
                    .font(.body.weight(.heavy))
                Text(feature.detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                if let target = feature.target {
                    Button("Show me") { done(target) }
                        .font(.footnote.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Theme.primarySoft, in: Capsule())
                        .foregroundStyle(Theme.onPrimarySoft)
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    /// "Version 0.1.0 · Dec 21".
    static func versionLine(date: String) -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        return [version.map { "Version \($0)" }, date].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Settings › What's new (50.3): every update, newest first.
struct WhatsNewHistoryView: View {
    var body: some View {
        List {
            ForEach(WhatsNew.all) { release in
                Section {
                    ForEach(release.features) { feature in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(feature.emoji) \(feature.title)")
                                .font(.body.weight(.semibold))
                            Text(feature.detail)
                                .font(.footnote)
                                .foregroundStyle(Theme.secondaryText)
                        }
                        .listRowBackground(Theme.surface)
                    }
                } header: {
                    SectionTitle(release.date)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .foregroundStyle(Theme.text)
        .navigationTitle("What's new")
    }
}

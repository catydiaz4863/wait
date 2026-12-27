import SwiftUI

/// Settings → Help → Things wait. can do. A ✓ on what I've used; "Try it" opens the rest.
struct FeatureChecklistView: View {
    /// Closes Settings, so the chat can open over Home.
    let closeSettings: () -> Void

    @State private var used = TipLog.load().used
    @State private var showsFriends = false
    @State private var opensStyle = false
    @State private var opensPlaces = false

    /// Challenges only for people the server shows them to.
    private var features: [Feature] {
        Feature.allCases.filter { $0 != .challenge || Challenges.shared.isShown }
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    Text("\(used.count) of \(features.count) ✨")
                        .font(.largeTitle.weight(.bold))
                    Text("No pressure. Try one when you feel like it.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(features) { feature in
                    row(feature)
                }
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Things wait. can do")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { used = TipLog.load().used }
        .navigationDestination(isPresented: $opensStyle) { NotificationStyleView() }
        .navigationDestination(isPresented: $opensPlaces) { LocationSettingsView() }
        .sheet(isPresented: $showsFriends) { YouView(showsSettingsButton: false).environment(ItemStore.shared) }
    }

    private func row(_ feature: Feature) -> some View {
        let done = used.contains(feature)
        return HStack(spacing: 12) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(done ? Theme.primary : Theme.secondaryText.opacity(0.5))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(feature.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(done ? Theme.secondaryText : Theme.text)
                    if feature.isNew && !done {
                        Text("NEW")
                            .font(.caption2.weight(.heavy))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.primary.opacity(0.15), in: Capsule())
                            .foregroundStyle(Theme.primary)
                    }
                }
                Text(feature.detail)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 4)
            if !done {
                Button("Try it") { tryIt(feature) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.primary)
                    .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Done" : "Not tried yet")
    }

    private func tryIt(_ feature: Feature) {
        Haptics.tap()
        switch feature.tryIt {
        case .notificationStyle: opensStyle = true
        case .myPlaces: opensPlaces = true
        case .friends: showsFriends = true
        case .chat(let chat):
            closeSettings()
            after { TipOpener.chat(chat) }
        case .photos:
            closeSettings()
            after { TipOpener.photos() }
        case .seeWith:
            closeSettings()
            after { TipOpener.seeWith() }
        case .whatNow:
            closeSettings()
            after { AppRouter.shared.showsWhatNow = true }
        case .occasion:
            closeSettings()
            after { TipOpener.occasion() }
        case .habits, .newChallenge, .month:
            closeSettings()
            let place: AppRouter.GoTo.Place = switch feature.tryIt {
            case .newChallenge: .newChallenge
            case .month: .month
            default: .habits
            }
            after { AppRouter.shared.goTo = AppRouter.GoTo(place: place) }
        case .wakeUp, .none:
            break
        }
    }

    /// Once Settings has slid away, so the chat has somewhere to open.
    private func after(_ open: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            open()
        }
    }
}

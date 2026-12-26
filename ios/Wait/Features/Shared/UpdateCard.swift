import SwiftUI

/// "A new wait. is ready": a small card on TestFlight builds when testers have a newer one.
/// Update opens TestFlight; "Get updates by themselves" shows how to turn on Automatic
/// Updates there. Closing it any way means not again for this build (AppUpdates.closed).
struct UpdateCard: View {
    let build: Int
    @State private var updates = AppUpdates.shared
    @State private var showsSteps = false
    @Binding var detent: PresentationDetent
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if showsSteps { steps } else { card }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(Theme.text)
    }

    private var card: some View {
        VStack(spacing: 14) {
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Later")
            }
            .padding(.bottom, -36)

            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Theme.primary)
                .frame(width: 64, height: 64)
                .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .accessibilityHidden(true)

            VStack(spacing: 6) {
                Text(brand: "A new wait. is ready")
                    .font(.title3.weight(.bold))
                Text("Build \(build) is out. Updating takes a few seconds in TestFlight, and nothing you've saved changes.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            Button {
                updates.openTestFlight()
                dismiss()
            } label: {
                Text("Update in TestFlight")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.onPrimary)
            }
            .buttonStyle(.plain)

            Button {
                showsSteps = true
                detent = .large
            } label: {
                Text("Get updates by themselves")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Theme.primarySoft, in: Capsule())
                    .foregroundStyle(Theme.onPrimarySoft)
            }
            .buttonStyle(.plain)

            Button("Later") { dismiss() }
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.primary)
                .frame(minHeight: 44)
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 18) {
            Button {
                showsSteps = false
                detent = .medium
            } label: {
                Label("Back", systemImage: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .foregroundStyle(Theme.primary)

            VStack(alignment: .leading, spacing: 6) {
                Text(brand: "Never miss a new wait.")
                    .font(.title2.weight(.bold))
                Text("Turn this on once in TestFlight and new builds install by themselves.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }

            VStack(spacing: 0) {
                step(1, "Open **TestFlight**")
                Divider().padding(.leading, 60)
                step(2, "Tap wait. in the list")
                Divider().padding(.leading, 60)
                step(3, "Turn on **Automatic Updates**")
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            Text("Don't see it? Update TestFlight from the App Store first. TestFlight tells you each time it installs one.")
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)

            Spacer(minLength: 0)

            Button {
                updates.openTestFlight()
                dismiss()
            } label: {
                Text("Open TestFlight")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Theme.primary, in: Capsule())
                    .foregroundStyle(Theme.onPrimary)
            }
            .buttonStyle(.plain)

            Button("Done") { dismiss() }
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.primary)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 14) {
            Text("\(number)")
                .font(.subheadline.weight(.bold))
                .frame(width: 32, height: 32)
                .background(Theme.primarySoft, in: Circle())
                .foregroundStyle(Theme.onPrimarySoft)
                .accessibilityHidden(true)
            Text(brand: text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .accessibilityElement(children: .combine)
    }
}

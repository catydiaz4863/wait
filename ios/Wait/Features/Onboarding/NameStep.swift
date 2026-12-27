import PhotosUI
import SwiftUI

/// 57.1: right after signing in, "What should friends call you?" A name is a must (it's
/// how you show up on lists, plans and friend requests); a picture and colors are optional. People
/// who skipped it before see this once, the next time they open the app.
struct NameStep: View {
    /// When to ask: signed in, and either new (once, with Apple's name filled in) or nameless.
    static let doneKey = "nameStepDone"

    static func needed(signedIn: Bool, setupDone: Bool, loaded: Bool, name: String?, stepDone: Bool) -> Bool {
        guard signedIn, loaded else { return false }
        if clean(name ?? "").isEmpty { return true }
        return !setupDone && !stepDone
    }

    static func clean(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30))
    }

    @State private var friends = Friends.shared
    @State private var pictures = Pictures.shared
    @State private var name = Friends.shared.myName ?? ""
    @State private var picked: PhotosPickerItem?
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var typing: Bool

    private var ready: Bool { !Self.clean(name).isEmpty && !busy }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Hi! What should friends call you?")
                .font(.largeTitle.weight(.bold))
                .padding(.top, 40)
            Text("This is how you show up on lists, plans and friend requests.")
                .foregroundStyle(Theme.secondaryText)

            PhotosPicker(selection: $picked, matching: .images) {
                ZStack {
                    if pictures.image(for: "me") != nil {
                        Avatar(name: Self.clean(name).isEmpty ? "?" : name, id: "me", size: 104)
                    } else {
                        Circle()
                            .strokeBorder(Theme.primary, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                            .background(Circle().fill(Theme.surface))
                            .frame(width: 104, height: 104)
                            .overlay {
                                VStack(spacing: 2) {
                                    Text("📷").font(.title)
                                    Text("Add a picture").font(.caption).foregroundStyle(Theme.secondaryText)
                                }
                            }
                    }
                    if busy { ProgressView() }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .accessibilityLabel("Add a picture, optional")

            TextField("Your name", text: $name)
                .font(.title3)
                .textContentType(.givenName)
                .submitLabel(.done)
                .focused($typing)
                .onSubmit(save)
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.primary.opacity(typing ? 0.9 : 0.3)))

            Text(problem ?? "The picture is optional. Your name isn't: you can change it anytime in You.")
                .font(.footnote)
                .foregroundStyle(problem == nil ? Theme.secondaryText : Theme.error)

            // The colors, from the old last intro card: the screen recolors as you tap.
            VStack(alignment: .leading, spacing: 8) {
                Text("YOUR COLORS")
                    .font(.caption.weight(.bold))
                    .tracking(0.6)
                    .foregroundStyle(Theme.secondaryText)
                ColorDots()
            }
            .padding(.top, 10)

            Spacer()

            Button(action: save) {
                Text(busy ? "Saving…" : "Next")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!ready)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background)
        .tint(Theme.primary)
        .onAppear { if Self.clean(name).isEmpty { typing = true } }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                busy = true
                defer { busy = false }
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                do {
                    try await pictures.setMine(image)
                    problem = nil
                } catch {
                    problem = "That picture didn't save. You can add one later in You."
                }
            }
        }
    }

    private func save() {
        let clean = Self.clean(name)
        guard !clean.isEmpty, !busy else { return }
        busy = true
        Task {
            do {
                if clean != friends.myName { try await friends.setName(clean) }
                UserDefaults.standard.set(true, forKey: Self.doneKey)
                Haptics.success()
            } catch {
                problem = "Couldn't save your name. Check your connection and try again."
            }
            busy = false
        }
    }
}

/// Every theme as one tappable dot, soft then bold. Changes the whole app right away;
/// more in Settings › Appearance & voice.
struct ColorDots: View {
    @Bindable private var theme = ThemeSettings.shared

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(Theme.Name.soft + Theme.Name.bold) { name in
                    let picked = theme.choice == name
                    let swatches = name.spec.swatches
                    Button {
                        theme.choice = name
                        Haptics.light()
                    } label: {
                        Circle()
                            .fill(Color(hex: swatches.count > 2 ? swatches[2] : swatches.first ?? 0))
                            .overlay(Circle().fill(Color(hex: swatches.last ?? 0)).padding(11))
                            .frame(width: 38, height: 38)
                            .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 2))
                            .padding(3)
                            .overlay(Circle().strokeBorder(picked ? Theme.text : .clear, lineWidth: 2.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name.label)
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
            .padding(.horizontal, 2)
        }
        .scrollIndicators(.hidden)
    }
}

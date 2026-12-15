import PhotosUI
import SwiftUI

/// You → tap my picture: choose one, take one, or take it off. Optional; friends see it
/// next to my name. Made small on this phone before it's saved, and deleted with my account.
struct PictureView: View {
    let name: String

    @Environment(\.dismiss) private var dismiss
    @State private var pictures = Pictures.shared
    @State private var picked: PhotosPickerItem?
    @State private var takingOne = false
    @State private var busy = false
    @State private var problem: String?

    private var hasPicture: Bool { pictures.image(for: "me") != nil }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    ZStack {
                        Avatar(name: name, id: "me", size: 120)
                        if busy { ProgressView().controlSize(.large) }
                    }
                    Text("Friends see it next to your name.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                PhotosPicker(selection: $picked, matching: .images) {
                    Label { Text("Choose a photo").foregroundStyle(Theme.text) } icon: { Text("📷") }
                }
                if CameraPicker.isAvailable {
                    Button {
                        takingOne = true
                    } label: {
                        Label { Text("Take one").foregroundStyle(Theme.text) } icon: { Text("🤳") }
                    }
                }
                if hasPicture {
                    Button("Remove picture", role: .destructive) { set(nil) }
                }
            } footer: {
                Text(problem ?? "Made small before it's saved, and deleted with your account.")
                    .foregroundStyle(problem == nil ? Theme.secondaryText : Theme.error)
            }
        }
        .disabled(busy)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Your picture")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    set(image)
                } else {
                    problem = "Couldn't open that photo. Try another?"
                }
                picked = nil
            }
        }
        .fullScreenCover(isPresented: $takingOne) {
            CameraPicker(front: true) { image in set(image) }
                .ignoresSafeArea()
        }
    }

    private func set(_ image: UIImage?) {
        busy = true
        problem = nil
        Task {
            do {
                try await pictures.setMine(image)
                Haptics.success()
            } catch {
                problem = error.localizedDescription
            }
            busy = false
        }
    }
}

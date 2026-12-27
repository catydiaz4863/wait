import PhotosUI
import SwiftUI

// 🖼 Pictures on list things (64). Saved on this phone only (ListPhotos).

/// 📷 Take · 🖼 Choose · 📋 Paste (64.4). "Choose" uses Apple's picker, so wait. only gets
/// the one photo picked, never the whole library.
struct PhotoSourceButtons: View {
    /// True while the camera or picker is up, so the box it's in stays open.
    @Binding var busy: Bool
    let onPick: (UIImage) -> Void

    @State private var taking = false
    @State private var choosing = false
    @State private var picked: PhotosPickerItem?
    @State private var canPaste = UIPasteboard.general.hasImages
    @State private var membership = Membership.shared
    @State private var showsPlus = false

    var body: some View {
        if membership.hasPictures {
            sources
        } else {
            // Pictures are a Plus + Photos extra. Photos already added stay.
            source("🖼 Add pictures with Plus + Photos") { showsPlus = true }
                .sheet(isPresented: $showsPlus) { PlusView() }
        }
    }

    private var sources: some View {
        HStack(spacing: 8) {
            if CameraPicker.isAvailable {
                source("📷 Take") {
                    busy = true
                    taking = true
                }
            }
            source("🖼 Choose") {
                busy = true
                choosing = true
            }
            if canPaste {
                source("📋 Paste") {
                    if let image = UIPasteboard.general.image {
                        onPick(image)
                        Haptics.tap()
                    }
                }
            }
        }
        .photosPicker(isPresented: $choosing, selection: $picked, matching: .images)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    onPick(image)
                }
                busy = false
            }
        }
        .onChange(of: choosing) { _, up in
            if !up, picked == nil { busy = false }
        }
        .fullScreenCover(isPresented: $taking, onDismiss: { busy = false }) {
            CameraPicker { image in onPick(image) }
                .ignoresSafeArea()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIPasteboard.changedNotification)) { _ in
            canPaste = UIPasteboard.general.hasImages
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            canPaste = UIPasteboard.general.hasImages
        }
    }

    private func source(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// "🔒 Saved on this phone · location removed" (64.4).
struct PhotoLockLine: View {
    var body: some View {
        Text("🔒 Saved on this phone · location removed")
            .font(.caption)
            .foregroundStyle(Theme.secondaryText)
    }
}

/// A thing's picture, where the emoji usually goes (64.2), or the big one in the grid (64.3).
/// No picture: a dashed 📷. A picture saved on someone else's phone: a gray box that says so (64.7).
struct ListPhotoThumb: View {
    let entry: ListEntry
    var width: CGFloat = 56
    var height: CGFloat = 56
    var corner: CGFloat = 12
    /// "on Ale's phone"
    var elsewhere = "on another phone"

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        Group {
            if let image = ListPhotos.thumbnail(entry.photo, side: max(width, height)) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipShape(shape)
                    .accessibilityLabel("Picture of \(entry.text)")
            } else if entry.photo != nil {
                VStack(spacing: 2) {
                    Text("🖼")
                    Text(elsewhere)
                        .font(.system(size: width < 80 ? 9 : 12))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(Theme.secondaryText)
                .padding(4)
                .frame(width: width, height: height)
                .background(Theme.surfaceSecondary, in: shape)
                .accessibilityLabel("Picture saved \(elsewhere)")
            } else {
                Image(systemName: "camera")
                    .font(width < 80 ? .body : .title)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: width, height: height)
                    .overlay(shape.strokeBorder(Theme.border, style: StrokeStyle(lineWidth: 2, dash: [5, 4])))
                    .accessibilityLabel("Add a picture")
            }
        }
    }
}

/// Tap the dashed 📷 on a row: add its picture right there.
struct AddPhotoSheet: View {
    let entry: ListEntry

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a picture")
                .font(.headline)
            Text(entry.text)
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(2)
            PhotoSourceButtons(busy: $busy) { image in
                guard let id = ListPhotos.save(image) else { return }
                var changed = store.entries.first { $0.id == entry.id } ?? entry
                let old = changed.photo
                changed.photo = id
                store.update(changed)
                if let old, old != id { ListPhotos.remove(old) }
                Haptics.success()
                dismiss()
            }
            PhotoLockLine()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .presentationDetents([.height(230)])
        .presentationDragIndicator(.visible)
    }
}

/// Which picture the viewer opens on.
struct PhotoViewing: Identifiable {
    let id: String
    /// The things with a picture on this phone, in the list's order.
    let order: [String]
}

/// Opening a picture (64.5): big, on black. Swipe left and right like an album, pinch to
/// zoom, swipe down to close.
struct ListPhotoViewer: View {
    let viewing: PhotoViewing
    var looksOnly = false
    var canPlan = false
    /// 📸 A diary (65): its day instead of ✓ Done.
    var diary = false
    let onEdit: (ListEntry) -> Void

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var current: String
    @State private var drop: CGFloat = 0
    @State private var planning: AddStart?

    init(viewing: PhotoViewing, looksOnly: Bool = false, canPlan: Bool = false, diary: Bool = false,
         onEdit: @escaping (ListEntry) -> Void) {
        self.viewing = viewing
        self.looksOnly = looksOnly
        self.canPlan = canPlan
        self.diary = diary
        self.onEdit = onEdit
        _current = State(initialValue: viewing.id)
    }

    private var entries: [ListEntry] {
        viewing.order.compactMap { id in store.entries.first { $0.id == id && $0.deletedAt == nil && ListPhotos.isHere($0.photo) } }
    }

    var body: some View {
        let shown = entries
        let index = shown.firstIndex { $0.id == current } ?? 0
        ZStack {
            Color.black.ignoresSafeArea()
                .opacity(1 - min(Double(abs(drop)) / 400, 0.6))
            VStack(spacing: 12) {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Close")
                    Spacer()
                    if shown.count > 1 {
                        Text("\(index + 1) of \(shown.count)")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    Spacer()
                    if !looksOnly, index < shown.count {
                        Button("Edit") {
                            let entry = shown[index]
                            dismiss()
                            onEdit(entry)
                        }
                        .font(.body.weight(.bold))
                        .frame(width: 44, height: 44)
                    } else {
                        Color.clear.frame(width: 44, height: 44)
                    }
                }
                .padding(.horizontal, 8)

                TabView(selection: $current) {
                    ForEach(shown) { entry in
                        ZoomablePhoto(image: ListPhotos.image(entry.photo))
                            .tag(entry.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .offset(y: drop)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 20)
                        .onChanged { value in
                            if abs(value.translation.height) > abs(value.translation.width) { drop = value.translation.height }
                        }
                        .onEnded { value in
                            if value.translation.height > 120 { dismiss() } else { withAnimation(.spring) { drop = 0 } }
                        })

                if index < shown.count {
                    details(shown[index])
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                }
            }
        }
        .tint(Theme.primary)
        .onChange(of: shown.isEmpty) { _, empty in
            if empty { dismiss() }
        }
        .sheet(item: $planning) { start in
            AddView(start: start)
        }
    }

    private func details(_ entry: ListEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if diary {
                Text(Diary.longDay(Diary.date(entry, calendar: .current), calendar: .current))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            if !entry.text.isEmpty {
                Text(entry.text)
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(.white)
            }
            if diary, let note = entry.note, !note.isEmpty {
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(3)
            }
            if let tags = entry.tags, !tags.isEmpty {
                Text(tags.map { "#\($0)" }.joined(separator: "  "))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            if !looksOnly {
                HStack(spacing: 8) {
                    if !diary {
                    pill(entry.isDone ? "Not done" : "✓ Done", on: !entry.isDone) {
                        store.toggle(entry)
                        if entry.isDone { Haptics.tap() } else { Haptics.success() }
                    }
                    }
                    if canPlan {
                        pill("📅 Plan it") {
                            planning = AddStart(title: entry.text, place: entry.place?.label ?? entry.location)
                        }
                    }
                    pill("🗑 Remove picture") {
                        var changed = entry
                        let old = changed.photo
                        changed.photo = nil
                        store.update(changed)
                        ListPhotos.remove(old)
                        Haptics.tap()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pill(_ title: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.bold))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .foregroundStyle(on ? Theme.onPrimary : .white)
                .background(on ? Theme.primary : Color.white.opacity(0.15), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Pinch to zoom; double-tap to go back.
private struct ZoomablePhoto: View {
    let image: UIImage?
    @State private var scale: CGFloat = 1
    @State private var last: CGFloat = 1

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .scaleEffect(scale)
                    .gesture(
                        MagnifyGesture()
                            .onChanged { value in scale = min(max(last * value.magnification, 1), 4) }
                            .onEnded { _ in last = scale })
                    .onTapGesture(count: 2) {
                        withAnimation(.spring) {
                            scale = 1
                            last = 1
                        }
                    }
            } else {
                Color.clear
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

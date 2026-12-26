import LinkPresentation
import SwiftUI

/// The add box at the top of a list (51.1, 51.2, 52 A3). A plain list: type, Return, done.
/// A list with fields: they show right in the box as soon as you type, all skippable.
/// Only the name is needed. Never pops up the map on its own (51.13).
struct ListQuickAdd: View {
    let list: ItemList
    let features: ListAddOns
    let me: String
    /// One thing added by hand (61.1): a recipe opens right away.
    var onAdded: (ListEntry) -> Void = { _ in }

    @Environment(ItemStore.self) private var store
    @AppStorage(LocationLevel.storageKey) private var locationLevel = LocationLevel.search.rawValue
    @FocusState private var focused: Bool
    @State private var text = ""
    @State private var location = ""
    @State private var place: Place?
    @State private var link = ""
    @State private var quantity = 1
    @State private var tagText = ""
    @State private var forWho = ""
    @State private var ratings: [String: Int] = [:]
    /// Your own fields (53.4): field id → what's typed or picked.
    @State private var ownValues: [String: String] = [:]
    /// Stages (55.5): skip it and it starts in the first.
    @State private var stage: ListStage?
    /// A pasted link's name (51.12): from the page when it can, always mine to change.
    @State private var callIt = ""
    /// Pasted a bunch (60.4): each line becomes its own thing, once I tap Add.
    @State private var pastedLines: [String] = []
    @State private var pastedURL: URL?
    @State private var searchingMap = false
    /// 🖼 Its picture (64.4), saved on this phone when it's added.
    @State private var photo: UIImage?
    /// The camera or photo picker is up: the box stays open behind it.
    @State private var pickingPhoto = false

    private var scored: [RatingScale] { features.ratings.filter { $0.style != .votes } }
    private var hasFields: Bool {
        features.place || features.link || features.quantity || features.tags || features.forWho || !scored.isEmpty
            || !features.liveOwn.isEmpty || features.liveStages != nil || features.photos
    }
    private var open: Bool {
        (focused || !text.isEmpty || photo != nil || pickingPhoto) && (hasFields || pastedURL != nil)
    }
    private var canMap: Bool { locationLevel != LocationLevel.off.rawValue }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.primary)
                // Grows for a pasted block, so its lines survive; Return still adds (60.4).
                TextField("Add something…", text: $text, axis: .vertical)
                    .font(open ? .body.weight(.semibold) : .body)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { add() }
            }
            .onChange(of: text) { _, typed in
                guard typed.contains(where: \.isNewline) else { noticeLink(typed); return }
                let lines = Recipes.lines(typed, numbered: true)
                if lines.count > 1 {
                    pastedLines = lines
                    text = ""
                } else {
                    // Return on one line: add it, like before.
                    text = lines.first ?? ""
                    if !text.isEmpty { add() }
                }
            }

            if !pastedLines.isEmpty {
                pastedBox
            }

            if let pastedURL {
                linkName(pastedURL)
            }
            if open && hasFields {
                fields
            }
            if open {
                HStack {
                    Text("Only the name is needed")
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                    Spacer()
                    Button {
                        add()
                    } label: {
                        Label("Add", systemImage: "plus")
                            .font(.subheadline.weight(.bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.isEmpty)
                }
            }
        }
        .padding(.vertical, open ? 4 : 0)
        .sheet(isPresented: $searchingMap) {
            PlaceSearchSheet(prompt: "Find it on the map", start: location.isEmpty ? text : location, current: place) { picked, typed in
                if let picked {
                    place = picked
                    location = ""
                    // The name stays mine (51.13); empty, it's the place's.
                    if text.trimmingCharacters(in: .whitespaces).isEmpty { text = picked.name }
                } else {
                    place = nil
                    location = typed
                }
            }
        }
    }

    // MARK: Fields

    @ViewBuilder private var fields: some View {
        if features.photos {
            pictureField
        }
        if let stages = features.liveStages {
            HStack(spacing: 8) {
                Text("🪜 Stage")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.secondaryText)
                StagePicker(stages: stages, picked: stage ?? stages.first { !$0.finished }) { stage = $0 }
            }
            .fieldBox()
        }
        if features.place {
            HStack(spacing: 8) {
                if let place {
                    HStack(spacing: 6) {
                        Text("📍")
                        VStack(alignment: .leading, spacing: 1) {
                            Text(place.name).font(.subheadline.weight(.semibold))
                            if !place.address.isEmpty {
                                Text(place.address).font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        Spacer(minLength: 0)
                        Button {
                            self.place = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondaryText)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Keep just the name")
                    }
                    .fieldBox()
                } else {
                    labeled("📍 Place") {
                        TextField("Anything, like “the truck on 10th”", text: $location)
                    }
                }
                if canMap {
                    Button {
                        searchingMap = true
                    } label: {
                        Label("Map", systemImage: "magnifyingglass")
                            .font(.caption.weight(.bold))
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Find it on the map")
                }
            }
        }
        if features.link, pastedURL == nil {
            labeled("🔗 Link") {
                TextField("Paste one", text: $link)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        }
        if features.quantity {
            HStack {
                Text("🔢 How many").font(.caption.weight(.bold)).foregroundStyle(Theme.secondaryText)
                Spacer()
                Stepper(value: $quantity, in: 1...99) {
                    Text("× \(quantity)").font(.subheadline.weight(.bold))
                }
                .fixedSize()
            }
        }
        if features.tags {
            labeled("🏷 Tags") {
                TextField("date night, quick", text: $tagText)
                    .textInputAutocapitalization(.never)
            }
        }
        if features.forWho {
            labeled("🙂 For who") {
                TextField("A name", text: $forWho)
                    .textInputAutocapitalization(.words)
            }
        }
        ForEach(features.liveOwn) { field in
            OwnFieldInput(field: field, value: Binding(
                get: { ownValues[field.id] ?? "" },
                set: { ownValues[field.id] = $0 }))
        }
        ForEach(scored) { scale in
            RatingPicker(scale: scale, value: Binding(
                get: { ratings[scale.id] ?? 0 },
                set: { ratings[scale.id] = $0 }))
                .font(.caption)
        }
    }

    /// 🖼 Picture (64.4): take, pick or paste. Made smaller and the location taken out.
    private var pictureField: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let photo {
                HStack(alignment: .top, spacing: 10) {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 84, height: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 6) {
                        PhotoLockLine()
                        Button("Remove picture", role: .destructive) { self.photo = nil }
                            .font(.caption.weight(.bold))
                            .buttonStyle(.borderless)
                    }
                    Spacer(minLength: 0)
                }
            } else {
                Text("🖼 Picture")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.secondaryText)
                PhotoSourceButtons(busy: $pickingPhoto) { picked in
                    photo = picked
                }
            }
        }
        .fieldBox()
    }

    /// "🔗 You pasted a link · Call it: Birria tacos" (51.12). Like a Markdown link: a name
    /// I can read, with the link behind it.
    private func linkName(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("🔗 You pasted a link")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.secondaryText)
            labeled("Call it") {
                TextField(ListItems.host(url.absoluteString) ?? "A name", text: $callIt)
            }
            Text(url.absoluteString)
                .font(.caption2)
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func labeled<Field: View>(_ label: String, @ViewBuilder field: () -> Field) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.secondaryText)
                .frame(minWidth: 78, alignment: .leading)
            field()
                .font(.subheadline)
        }
        .fieldBox()
    }

    /// "You pasted 5 lines · Add 5" (60.4).
    private var pastedBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(pastedLines.prefix(8).joined(separator: "\n") + (pastedLines.count > 8 ? "\n+ \(pastedLines.count - 8) more" : ""))
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Text("You pasted \(pastedLines.count) lines")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                Button("Cancel") { pastedLines = [] }
                    .font(.subheadline)
                    .buttonStyle(.borderless)
                Button {
                    for line in pastedLines.prefix(100) { store.addEntry(line, to: list) }
                    ListUse.record(list.id)
                    pastedLines = []
                    Haptics.success()
                } label: {
                    Text("Add \(min(pastedLines.count, 100))")
                        .font(.subheadline.weight(.bold))
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(10)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: Adding

    /// What the thing is called: what I typed, or a pasted link's name.
    private var name: String {
        if pastedURL != nil {
            let named = callIt.trimmingCharacters(in: .whitespacesAndNewlines)
            return named.isEmpty ? (ListItems.host(text) ?? text) : named
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func noticeLink(_ typed: String) {
        let url = ListItems.pastedLink(typed)
        guard url != pastedURL else { return }
        pastedURL = url
        callIt = ""
        guard let url else { return }
        // The page's own title, fetched from this phone (nothing goes through wait.).
        Task {
            let title = try? await LPMetadataProvider().startFetchingMetadata(for: url).title
            if pastedURL == url, callIt.isEmpty, let title, !title.isEmpty { callIt = title }
        }
    }

    private func add() {
        guard !name.isEmpty, var entry = store.addEntry(name, to: list) else { return }
        ListUse.record(list.id)
        if let pastedURL {
            entry.link = pastedURL.absoluteString
        } else if features.link {
            entry.link = link
        }
        if features.place {
            entry.place = place
            entry.location = place == nil ? ItemStore.nonEmpty(location) : nil
        }
        if features.quantity { entry.quantity = quantity }
        if features.tags { entry.tags = ListItems.tags(from: tagText) }
        if features.forWho { entry.forWho = forWho }
        if features.photos, let photo { entry.photo = ListPhotos.save(photo) }
        entry.fieldValues = ListItems.merged(nil, ownValues, fields: features.liveOwn)
        let mine = ratings.filter { $0.value > 0 }
        if entry.link != nil || entry.place != nil || entry.location != nil || entry.quantity != nil
            || entry.tags != nil || !(entry.forWho ?? "").isEmpty || entry.fieldValues != nil || entry.photo != nil {
            store.update(entry)
        }
        // Mine: on a shared list, my own row (54).
        if !mine.isEmpty { store.setMyRatings(entry, mine) }
        if let stage, features.liveStages != nil { store.setStage(entry, stage) }
        reset()
        Haptics.tap()
        if features.recipe {
            // 🍳 A recipe is just a name until it has ingredients: open it now (61.1).
            // The keyboard goes first, then the recipe opens: opening it while the keyboard
            // was still closing left the list short, with a black gap where the keyboard was.
            focused = false
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onAdded(entry) }
        } else {
            focused = true  // keep typing the next one
        }
    }

    private func reset() {
        text = ""
        location = ""
        place = nil
        link = ""
        quantity = 1
        tagText = ""
        forWho = ""
        ratings = [:]
        ownValues = [:]
        stage = nil
        callIt = ""
        pastedURL = nil
        photo = nil
    }
}

private extension View {
    func fieldBox() -> some View {
        padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

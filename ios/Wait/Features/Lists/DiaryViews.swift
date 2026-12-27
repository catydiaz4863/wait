import SwiftUI

// 📸 Diary lists (65): no checking, each thing has a day, newest first.

// MARK: - The list (65.2, 65.3, 65.4)

/// A day's page to open: one already there, or (nil) a new one for today.
struct DiaryPageTarget: Identifiable {
    let entryId: String?
    let id = UUID()
}

/// Today's button at the top of a diary: 📷 the camera when it has pictures, else ✍️ a
/// new page. Once today has one, it adds another.
struct DiaryTopButtons: View {
    let list: ItemList
    let hasToday: Bool
    let onCamera: () -> Void
    let onWrite: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Button {
                Haptics.tap()
                list.features.photos ? onCamera() : onWrite()
            } label: {
                Text(title)
                    .font(.body.weight(.heavy))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            if list.features.photos {
                Button("✍️ Write instead") {
                    Haptics.tap()
                    onWrite()
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderless)
            }
        }
    }

    private var title: String {
        if list.features.photos { return hasToday ? "📷 Add another" : "📷 Today’s picture" }
        return hasToday ? "✍️ Write another" : "✍️ Write today’s"
    }
}

/// The diary itself, by month: rows with the day first (65.3, 65.4), or the pictures two
/// across with their day on each (65.2). No circles anywhere.
struct DiarySections: View {
    let entries: [ListEntry]
    let grid: Bool
    let looksOnly: Bool
    let elsewhere: (ListEntry) -> String
    let onOpen: (ListEntry) -> Void
    let onPhoto: (ListEntry, [String]) -> Void
    let onDelete: (ListEntry) -> Void

    @State private var now = Date()
    private var calendar: Calendar { .current }

    var body: some View {
        let months = Diary.months(entries, now: now, calendar: calendar)
        let order = months.flatMap(\.entries).map(\.id)
        ForEach(months) { month in
            Section {
                if grid {
                    tiles(month.entries, order: order)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                } else {
                    ForEach(month.entries) { entry in
                        row(entry, order: order)
                            .listRowBackground(Theme.surface)
                            .swipeActions(edge: .trailing) {
                                if !looksOnly {
                                    Button(role: .destructive) { onDelete(entry) } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                    }
                }
            } header: {
                Text(month.entries.count == 1 ? month.title : "\(month.title) · \(month.entries.count)")
            }
        }
    }

    private func row(_ entry: ListEntry, order: [String]) -> some View {
        let date = Diary.date(entry, calendar: calendar)
        return HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text(date.formatted(.dateTime.day()))
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(Theme.primary)
                Text(date.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            .frame(width: 40)
            VStack(alignment: .leading, spacing: 3) {
                if !entry.text.isEmpty {
                    Text(entry.text)
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.text)
                }
                if let note = entry.note, !note.isEmpty {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                } else if entry.text.isEmpty {
                    Text("No note")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
                if let tags = entry.tags, !tags.isEmpty {
                    Text(tags.map { "#\($0)" }.joined(separator: "  "))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if entry.photo != nil {
                Button {
                    ListPhotos.isHere(entry.photo) ? onPhoto(entry, order) : onOpen(entry)
                } label: {
                    ListPhotoThumb(entry: entry, width: 52, height: 52, corner: 10, elsewhere: elsewhere(entry))
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { onOpen(entry) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func tiles(_ entries: [ListEntry], order: [String]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
            ForEach(entries) { entry in
                Color.clear
                    .aspectRatio(0.86, contentMode: .fit)
                    .overlay {
                        GeometryReader { geo in
                            if entry.photo != nil {
                                ListPhotoThumb(entry: entry, width: geo.size.width, height: geo.size.height, corner: 16,
                                               elsewhere: elsewhere(entry))
                            } else {
                                // Words only: the first lines, on a card.
                                Text(entry.text.isEmpty ? (entry.note ?? "") : entry.text)
                                    .font(.subheadline.weight(entry.text.isEmpty ? .regular : .bold))
                                    .foregroundStyle(Theme.text)
                                    .lineLimit(6)
                                    .padding(12)
                                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                        }
                    }
                    .overlay(alignment: .bottomLeading) {
                        Text(Diary.badge(entry, calendar: calendar))
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .padding(8)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        ListPhotos.isHere(entry.photo) ? onPhoto(entry, order) : onOpen(entry)
                    }
                    .contextMenu {
                        Button {
                            onOpen(entry)
                        } label: {
                            Label(looksOnly ? "Open" : "Edit", systemImage: "pencil")
                        }
                        if !looksOnly {
                            Button(role: .destructive) { onDelete(entry) } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                    .accessibilityLabel([Diary.badge(entry, calendar: calendar), entry.text].filter { !$0.isEmpty }.joined(separator: ", "))
            }
        }
    }
}

// MARK: - A page (65.5)

/// One day's page: a big place to write, like Notes, with its day, an optional title and
/// a picture. It saves when you close it, however you close it.
struct DiaryPage: View {
    let listId: String
    /// Nil: a new one for today.
    let entryId: String?
    var looksOnly = false

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var note = ""
    @State private var day = Date()
    @State private var tagText = ""
    @State private var newPhoto: UIImage?
    @State private var photoRemoved = false
    @State private var picking = false
    @State private var loaded = false
    @State private var saved = false
    @State private var confirmsDelete = false
    @FocusState private var writing: Bool

    private var entry: ListEntry? { entryId.flatMap { id in store.entries.first { $0.id == id && $0.deletedAt == nil } } }
    private var list: ItemList? { store.lists.first { $0.id == listId } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Title (optional)", text: $title, axis: .vertical)
                        .font(.title.weight(.heavy))
                        .disabled(looksOnly)
                    HStack(spacing: 6) {
                        Text("📅")
                        DatePicker("Day", selection: $day, displayedComponents: .date)
                            .labelsHidden()
                            .disabled(looksOnly)
                    }
                    .font(.subheadline)
                    ZStack(alignment: .topLeading) {
                        if note.isEmpty {
                            Text(looksOnly ? "" : "Write as much as you want…")
                                .foregroundStyle(Theme.secondaryText)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                        }
                        TextEditor(text: $note)
                            .focused($writing)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 260)
                            .disabled(looksOnly)
                    }
                    .font(.body)
                    picture
                    if list?.features.tags == true {
                        TextField("🏷 Tags, with commas", text: $tagText)
                            .textInputAutocapitalization(.never)
                            .padding(12)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .disabled(looksOnly)
                    }
                    if entry != nil, !looksOnly {
                        Button("Delete this day", role: .destructive) { confirmsDelete = true }
                            .font(.subheadline)
                            .padding(.top, 8)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle(Diary.longDay(day, calendar: .current))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        save()
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
            .alert("Delete this day?", isPresented: $confirmsDelete) {
                Button("Delete", role: .destructive) {
                    if let entry { store.delete(entry) }
                    saved = true
                    DiaryNotifications.sync()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Its words and picture go too.")
            }
        }
        .tint(Theme.primary)
        .onAppear(perform: load)
        // Swiped away: still saved (65.5).
        .onDisappear { save() }
    }

    @ViewBuilder private var picture: some View {
        let shows = newPhoto != nil || (!photoRemoved && entry?.photo != nil)
        if shows {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let newPhoto {
                        Image(uiImage: newPhoto).resizable().scaledToFill()
                    } else if let entry, ListPhotos.isHere(entry.photo) {
                        Image(uiImage: ListPhotos.image(entry.photo) ?? UIImage()).resizable().scaledToFill()
                    } else {
                        Text("The picture is saved on another phone.")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Theme.surface)
                    }
                }
                .frame(width: 200, height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                if !looksOnly {
                    Button {
                        newPhoto = nil
                        photoRemoved = true
                        Haptics.tap()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .black.opacity(0.6))
                            .padding(6)
                    }
                    .accessibilityLabel("Remove picture")
                }
            }
        }
        if !looksOnly {
            PhotoSourceButtons(busy: $picking) { image in
                newPhoto = image
                photoRemoved = false
            }
            PhotoLockLine()
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let entry {
            title = entry.text
            note = entry.note ?? ""
            day = Diary.date(entry, calendar: .current)
            tagText = (entry.tags ?? []).joined(separator: ", ")
        } else {
            writing = true
        }
    }

    private var tags: [String] {
        tagText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private func save() {
        guard !saved, !looksOnly, let list else { return }
        saved = true
        if var changed = entry {
            let before = changed
            changed.text = title.trimmingCharacters(in: .whitespacesAndNewlines)
            changed.note = note
            changed.day = Habits.dayKey(day, calendar: .current)
            changed.tags = tags
            if let newPhoto, let id = ListPhotos.save(newPhoto) {
                ListPhotos.remove(changed.photo)
                changed.photo = id
            } else if photoRemoved {
                ListPhotos.remove(changed.photo)
                changed.photo = nil
            }
            let empty = changed.text.isEmpty && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && changed.photo == nil
            if empty {
                store.delete(changed)
            } else if changed.text != before.text || (changed.note ?? "") != (before.note ?? "") || changed.day != before.day
                        || changed.photo != before.photo || (changed.tags ?? []) != (before.tags ?? []) {
                store.update(changed)
            }
            DiaryNotifications.sync()
        } else if store.addDiaryEntry(to: list, title: title, note: note, image: newPhoto, day: day, tags: tags) != nil {
            Haptics.success()
        }
    }
}

// MARK: - Today's picture (65.8)

/// From the reminder, the calendar block or 📷 on the list: the camera opens right away,
/// then a note and Save. A diary without pictures opens today's page instead.
struct DiaryCaptureView: View {
    let listId: String

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var note = ""
    @State private var camera = false
    @State private var picking = false
    @State private var opened = false

    private var list: ItemList? { store.lists.first { $0.id == listId && $0.deletedAt == nil } }

    var body: some View {
        if let list {
            if list.features.photos {
                capture(list)
            } else {
                DiaryPage(listId: list.id, entryId: nil)
            }
        } else {
            VStack(spacing: 12) {
                Text("This list is gone.")
                Button("Close") { dismiss() }
            }
            .foregroundStyle(Theme.secondaryText)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
        }
    }

    private func capture(_ list: ItemList) -> some View {
        let emoji = DiaryReminder.get(list.id).emoji
        return ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 12) {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.bold))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Close")
                    Spacer()
                    Text("\(emoji) \(list.name)")
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .frame(maxHeight: .infinity)
                        .padding(.horizontal, 16)
                    TextField("", text: $note, prompt: Text("Add a note (optional)").foregroundStyle(.white.opacity(0.5)),
                              axis: .vertical)
                        .lineLimit(1...3)
                        .foregroundStyle(.white)
                        .padding(12)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(.horizontal, 16)
                    HStack(spacing: 8) {
                        Button {
                            store.addDiaryEntry(to: list, note: note, image: image)
                            Haptics.success()
                            dismiss()
                        } label: {
                            Text("Save to \(list.name)")
                                .font(.body.weight(.heavy))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Retake") {
                            if CameraPicker.isAvailable { camera = true } else { self.image = nil }
                        }
                        .font(.body.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(Color.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                } else {
                    Spacer()
                    VStack(spacing: 12) {
                        Text("Today’s picture")
                            .font(.title3.weight(.heavy))
                            .foregroundStyle(.white)
                        PhotoSourceButtons(busy: $picking) { picked in image = picked }
                        Text("🔒 Saved on this phone · location removed")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                }
            }
        }
        .tint(Theme.primary)
        .onAppear {
            // The camera right away (65.8); a phone without one picks from Photos instead.
            guard !opened else { return }
            opened = true
            // Pictures are a Plus + Photos extra; without it, the buttons below say so.
            if CameraPicker.isAvailable && Membership.shared.hasPictures { camera = true }
        }
        .fullScreenCover(isPresented: $camera, onDismiss: {
            // Closed the camera without a picture: nothing to save, so it's done.
            if image == nil { dismiss() }
        }) {
            CameraPicker { picked in image = picked }
                .ignoresSafeArea()
        }
    }
}

// MARK: - ⏰ The daily reminder (65.6)

struct DiaryReminderSheet: View {
    let list: ItemList

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var reminder: DiaryReminder
    @State private var time: Date
    @State private var photos: Bool
    @State private var mode: Days
    @State private var denied = false

    init(list: ItemList) {
        self.list = list
        let saved = DiaryReminder.get(list.id)
        _reminder = State(initialValue: saved)
        _time = State(initialValue: Calendar.current.date(
            bySettingHour: saved.minutes / 60, minute: saved.minutes % 60, second: 0, of: Date()) ?? Date())
        _photos = State(initialValue: list.features.photos)
        _mode = State(initialValue: Self.mode(of: saved.days))
    }

    private enum Days: Hashable { case every, weekdays, pick }

    private static func mode(of days: [Int]?) -> Days {
        guard let picked = days, !picked.isEmpty, Set(picked).count < 7 else { return .every }
        return Set(picked) == Set(DiaryReminder.weekdays) ? .weekdays : .pick
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: $reminder.on) {
                        label("⏰ Remind me", reminder.on ? reminder.summary(calendar: .current) : "Off")
                    }
                    if reminder.on {
                        DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    if denied {
                        Text("Notifications are off for wait. Turn them on in the Settings app to get this.")
                    }
                }
                if reminder.on {
                    Section("Which days") {
                        Picker("Which days", selection: Binding(get: { mode }, set: { pick in
                            mode = pick
                            switch pick {
                            case .every: reminder.days = nil
                            case .weekdays: reminder.days = DiaryReminder.weekdays
                            case .pick: reminder.days = reminder.days ?? Array(1...7)
                            }
                        })) {
                            Text("Every day").tag(Days.every)
                            Text("Weekdays").tag(Days.weekdays)
                            Text("Pick days").tag(Days.pick)
                        }
                        .pickerStyle(.segmented)
                        if mode == .pick {
                            weekdayChips
                        }
                    }
                    Section {
                        Toggle(isOn: $reminder.calendar) {
                            label("📅 Show it on my calendar", "A small “\(reminder.emoji) \(list.name)” each of those days. Never busy for friends.")
                        }
                    }
                }
                Section {
                    Toggle(isOn: $photos) { label("🖼 Pictures", "A photo for each day") }
                    Toggle(isOn: $reminder.streak) { label("🔥 Count days in a row", "Shows on the list, never nags") }
                } footer: {
                    Text("Off until you turn it on. The reminder is yours alone, on this phone, and goes away with the list. Works with AI off.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(list.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { save() }.fontWeight(.bold)
                }
            }
            .onChange(of: reminder.on) { _, on in
                guard on else { return }
                Task {
                    let allowed = await NotificationManager.shared.requestPermission()
                    denied = !allowed
                }
            }
        }
        .tint(Theme.primary)
    }

    private var weekdayChips: some View {
        let names = Calendar.current.veryShortWeekdaySymbols
        let picked = Set(reminder.days ?? Array(1...7))
        return HStack(spacing: 6) {
            ForEach(1...7, id: \.self) { day in
                let on = picked.contains(day)
                Button {
                    var next = picked
                    if on { next.remove(day) } else { next.insert(day) }
                    if !next.isEmpty { reminder.days = next.sorted() }
                    Haptics.tap()
                } label: {
                    Text(names[day - 1])
                        .font(.subheadline.weight(.bold))
                        .frame(width: 36, height: 36)
                        .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                        .background(on ? Theme.primary : Theme.surface, in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func label(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail)
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private func save() {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        reminder.minutes = (parts.hour ?? 8) * 60 + (parts.minute ?? 0)
        if let picked = reminder.days, Set(picked).count == 7 { reminder.days = nil }
        DiaryReminder.set(reminder, for: list.id)
        if photos != list.features.photos, let current = store.lists.first(where: { $0.id == list.id }) {
            store.setAddOns(current.features.with(photos: photos), of: current)
        }
        DiaryNotifications.sync()
        Haptics.tap()
        dismiss()
    }
}

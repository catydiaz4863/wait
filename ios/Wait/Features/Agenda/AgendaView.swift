import SwiftUI

/// The main screen: today, the next 7 days, what I'm waiting on, and anytime stuff.
struct AgendaView: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    @State private var editorTarget: ItemEditorView.Target?
    @State private var showsDone = false
    @State private var showsSettings = false
    @State private var now = Date()

    var body: some View {
        let agenda = Agenda.build(from: store.items, now: now)

        NavigationStack {
            List {
                header

                Section {
                    if agenda.today.isEmpty {
                        Text("Nothing on today ✨")
                            .foregroundStyle(Theme.secondaryText)
                            .listRowBackground(Theme.surface)
                    } else {
                        ForEach(agenda.today) { row($0, showsDay: false) }
                    }
                } header: {
                    Text("Today")
                }

                if !agenda.doneToday.isEmpty {
                    Section {
                        DisclosureGroup(isExpanded: $showsDone) {
                            ForEach(agenda.doneToday) { row($0, showsDay: false) }
                        } label: {
                            Text(doneLabel(agenda.doneToday.count, week: agenda.doneThisWeek))
                                .font(.subheadline.weight(.semibold))
                        }
                        .listRowBackground(Theme.surface)
                    }
                }

                ForEach(agenda.upcoming) { group in
                    Section(ItemFormat.dayHeader(group.day, now: now)) {
                        ForEach(group.items) { row($0, showsDay: false) }
                    }
                }

                if !agenda.waiting.isEmpty {
                    Section("Waiting & owed") {
                        ForEach(agenda.waiting) { row($0, showsDay: false) }
                    }
                }

                if !agenda.anytime.isEmpty {
                    Section("Anytime") {
                        ForEach(agenda.anytime) { row($0, showsDay: false) }
                    }
                }

                if !agenda.later.isEmpty {
                    Section("Later") {
                        ForEach(agenda.later) { row($0, showsDay: true) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .foregroundStyle(Theme.text)
            .safeAreaInset(edge: .bottom) { captureButton }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showsSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(Theme.accent)
        .sheet(item: $editorTarget) { target in
            ItemEditorView(target: target)
                .environment(store)
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView()
                .environment(store)
                .environment(SyncService.shared)
        }
        .task {
            if await NotificationManager.shared.authorizationStatus() == .notDetermined {
                _ = await NotificationManager.shared.requestPermission()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                now = Date()
                store.runMaintenance()
                // Keeps the 7-day window of briefs and sweeps rolling forward.
                NotificationScheduler.shared.reschedule(items: store.items)
                Task { await SyncService.shared.sync() }
            case .background:
                SyncService.shared.syncBeforeSuspending()
            default:
                break
            }
        }
    }

    // MARK: - Pieces

    private var header: some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text("wait.")
                    .font(Theme.wordmark(size: 40))
                    .foregroundStyle(Theme.accent)
                Text(now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0))
        }
    }

    private var captureButton: some View {
        Button {
            editorTarget = .new
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus.circle.fill")
                Text("Anything on your mind?")
                Spacer()
            }
            .font(.body.weight(.semibold))
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(Theme.accent, in: Capsule())
            .foregroundStyle(Theme.onAccent)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func row(_ item: Item, showsDay: Bool) -> some View {
        ItemRowView(item: item, now: now, showsDay: showsDay) {
            toggleDone(item)
        }
        .contentShape(Rectangle())
        .onTapGesture { editorTarget = .edit(item) }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if item.status == .done {
                Button {
                    store.reopen(item)
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .tint(Theme.secondaryAction)
            } else {
                Button {
                    complete(item)
                } label: {
                    Label("Done", systemImage: "checkmark")
                }
                .tint(Theme.accent)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if item.status != .done {
                Button(role: .destructive) {
                    store.drop(item)
                } label: {
                    Label("Drop", systemImage: "xmark")
                }
                Button {
                    store.pushToTomorrow(item)
                    Haptics.light()
                } label: {
                    Label("Tomorrow", systemImage: "arrow.right")
                }
                .tint(Theme.secondaryAction)
            }
        }
        .listRowBackground(Theme.surface)
    }

    private func toggleDone(_ item: Item) {
        if item.status == .done {
            store.reopen(item)
        } else {
            complete(item)
        }
    }

    private func complete(_ item: Item) {
        store.complete(item)
        Haptics.success()
    }

    private func doneLabel(_ count: Int, week: Int) -> String {
        let today = count == 1 ? "1 done today" : "\(count) done today"
        return week > count ? "\(today) · \(week) this week ✨" : "\(today) ✨"
    }
}

import SwiftUI

/// The Lists tab: groceries, restaurants to try, packing… plus templates to start one.
struct ListsView: View {
    @Environment(ItemStore.self) private var store
    @State private var path: [String] = []
    @State private var naming = false
    @State private var newName = ""
    @State private var router = AppRouter.shared
    /// "Show me" on What's new: ✅ To-dos glows for a moment (50.2).
    @State private var glowing = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                // ✅ To-dos: always first, can't be deleted or moved (49.1).
                Section {
                    NavigationLink(value: TodosView.routeId) {
                        TodosRow(groups: TodoGroups.build(store.items, letGo: Missed.letGoIds(),
                                                          now: Date(), calendar: .current))
                    }
                    .listRowBackground(Theme.surface)
                    .overlay {
                        if glowing {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Theme.primary, lineWidth: 3)
                                .shadow(color: Theme.primary.opacity(0.6), radius: 8)
                                .padding(-6)
                                .allowsHitTesting(false)
                        }
                    }
                } footer: {
                    if glowing {
                        Text("👆 Here it is. Everything you need to do, in one place.")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.text)
                    }
                }

                if store.lists.isEmpty {
                    Section {
                        Text("Lists hold the stuff that isn't on your schedule: groceries, places to try, packing, gift ideas. Tell wait. \u{201C}need eggs\u{201D} or \u{201C}I want to try that ramen place\u{201D} and it files it for you.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                            .listRowBackground(Theme.surface)
                    }
                } else {
                    Section {
                        ForEach(store.lists) { list in
                            NavigationLink(value: list.id) {
                                ListRow(list: list, open: store.openCount(in: list),
                                        total: store.entries.filter { $0.listId == list.id }.count)
                            }
                            .listRowBackground(Theme.surface)
                        }
                    } header: {
                        SectionTitle("Your lists")
                    }
                }

                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                        ForEach(ListTemplate.all) { template in
                            TemplateTile(title: template.name, icon: template.icon) { start(template) }
                        }
                        TemplateTile(title: "Custom", icon: "plus") {
                            newName = ""
                            naming = true
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                } header: {
                    SectionTitle("Start a list")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Lists")
            .navigationDestination(for: String.self) { id in
                if id == TodosView.routeId {
                    TodosView(now: Date(), standalone: false)
                } else {
                    ListDetailView(listId: id)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        newName = ""
                        naming = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New list")
                }
            }
            .alert("New list", isPresented: $naming) {
                TextField("Name", text: $newName)
                Button("Create") {
                    let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    let list = store.createList(name: name)
                    path.append(list.id)
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .tint(Theme.primary)
        .onChange(of: router.highlightTodos) { _, tap in
            guard tap != nil else { return }
            path = []
            withAnimation(.easeOut(duration: 0.4)) { glowing = true }
            Task {
                try? await Task.sleep(for: .seconds(3))
                withAnimation(.easeIn(duration: 0.6)) { glowing = false }
                router.highlightTodos = nil
            }
        }
    }

    /// Opens the template's list, making it first if I don't have one by that name.
    private func start(_ template: ListTemplate) {
        Haptics.tap()
        if let existing = store.lists.first(where: { $0.name.localizedCaseInsensitiveCompare(template.name) == .orderedSame }) {
            path.append(existing.id)
        } else {
            let list = store.createList(name: template.name, kind: template.kind, icon: template.icon)
            path.append(list.id)
        }
    }
}

/// ✅ To-dos at the top of Lists: "2 today · 3 this week · 6 anytime".
private struct TodosRow: View {
    let groups: TodoGroups

    var body: some View {
        HStack(spacing: 14) {
            Text("✅")
                .font(.system(size: 22))
                .frame(width: 44, height: 44)
                .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("To-dos")
                    .font(.body.weight(.bold))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 0)
            Image(systemName: "pin.fill")
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityLabel("Pinned")
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        var parts: [String] = []
        if !groups.today.isEmpty { parts.append("\(groups.today.count) today") }
        let week = groups.thisWeek.count + groups.later.count
        if week > 0 { parts.append(groups.later.isEmpty ? "\(week) this week" : "\(week) coming up") }
        if !groups.anytime.isEmpty { parts.append("\(groups.anytime.count) anytime") }
        return parts.isEmpty ? "All clear ✨" : parts.joined(separator: " · ")
    }
}

/// A list in the overview: icon, name, how much is left.
private struct ListRow: View {
    let list: ItemList
    let open: Int
    let total: Int

    var body: some View {
        HStack(spacing: 14) {
            ListIcon(symbol: list.symbol)
            VStack(alignment: .leading, spacing: 3) {
                Text(list.name)
                    .font(.body.weight(.semibold))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        if total == 0 { return "Empty" }
        if open == 0 { return "All done ✓" }
        return open == 1 ? "1 to go" : "\(open) to go"
    }
}

/// The rounded icon tile lists use.
struct ListIcon: View {
    let symbol: String
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(Theme.onComplementary)
            .frame(width: size, height: size)
            .background(Theme.complementarySoft, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).strokeBorder(Theme.outline))
    }
}

/// A "start one" tile, in Lists and Habits.
struct TemplateTile: View {
    let title: String
    /// An SF Symbol, used when there's no emoji.
    let icon: String
    var emoji: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                if let emoji {
                    Text(emoji)
                        .font(.title2)
                } else {
                    Image(systemName: icon)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                }
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 84)
            .padding(.horizontal, 6)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

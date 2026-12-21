import SwiftUI

/// ↕ on Lists (48.15): how lists are sorted, and whether 👥 Shared or 🙂 My lists comes
/// first. 📌 Pinned always stays on top. Kept on this phone.
struct ListSortSheet: View {
    @Binding var sortRaw: String
    @Binding var firstRaw: String
    @Binding var orderRaw: String
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(ListsHome.Sort.allCases) { sort in
                        Button {
                            sortRaw = sort.rawValue
                            Haptics.tap()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sort.title)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(Theme.text)
                                    if let blurb = sort.blurb {
                                        Text(blurb)
                                            .font(.caption)
                                            .foregroundStyle(Theme.secondaryText)
                                    }
                                }
                                Spacer()
                                if sortRaw == sort.rawValue {
                                    Image(systemName: "checkmark")
                                        .font(.body.weight(.bold))
                                        .foregroundStyle(Theme.primary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Theme.surface)
                        .accessibilityAddTraits(sortRaw == sort.rawValue ? .isSelected : [])
                    }
                    if sortRaw == ListsHome.Sort.mine.rawValue {
                        NavigationLink {
                            ListOrderView(orderRaw: $orderRaw)
                                .environment(store)
                        } label: {
                            Label("Arrange my order", systemImage: "line.3.horizontal")
                        }
                        .listRowBackground(Theme.surface)
                    }
                } header: {
                    Text("Sort lists")
                }

                Section {
                    HStack(spacing: 8) {
                        firstChip(.shared, "👥 Shared")
                        firstChip(.mine, "🙂 My lists")
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                } header: {
                    Text("Show first")
                } footer: {
                    Text("📌 Pinned always stays on top. Change this anytime.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Sort lists")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Theme.primary)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func firstChip(_ first: ListsHome.First, _ title: String) -> some View {
        let on = firstRaw == first.rawValue
        return Button {
            firstRaw = first.rawValue
            Haptics.tap()
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(on ? Theme.primary : Theme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// "My order": drag the lists where I want them. Pinned ones aren't here: they're on top.
private struct ListOrderView: View {
    @Binding var orderRaw: String
    @Environment(ItemStore.self) private var store
    @State private var ids: [String] = []

    var body: some View {
        List {
            ForEach(ids, id: \.self) { id in
                if let list = store.lists.first(where: { $0.id == id }) {
                    HStack(spacing: 12) {
                        ListIcon(symbol: list.symbol, size: 32)
                        Text(list.name)
                            .lineLimit(2)
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .onMove { from, to in
                ids.move(fromOffsets: from, toOffset: to)
                orderRaw = ids.joined(separator: ",")
            }
        }
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("My order")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let unpinned = store.lists.filter { $0.deletedAt == nil && $0.pinnedAt == nil }
            ids = ListsHome.sorted(unpinned, by: .mine, use: [:],
                                   order: orderRaw.split(separator: ",").map(String.init), now: Date()).map(\.id)
        }
    }
}

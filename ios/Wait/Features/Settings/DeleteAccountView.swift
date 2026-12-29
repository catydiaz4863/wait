import SwiftUI

/// Settings › Account › Delete my account (S6): before anything goes, what will be lost.
/// My own things, then what my friends lose because I host it (plans and challenges are
/// cancelled and shared lists deleted, for everyone, and they're told), then Plus.
struct DeleteAccountView: View {
    @State private var store = ItemStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var losing: Losing?
    @State private var loading = true
    @State private var couldNotLoad = false
    /// Tapped Delete forever: the parent asks Apple, then deletes.
    let confirm: () -> Void

    struct Losing: Decodable {
        struct Thing: Decodable, Hashable { let title: String; let people: Int }
        let plans: [Thing]
        let challenges: [Thing]
        let lists: [Thing]
        let plus: Bool

        struct Row: Identifiable {
            let id: Int
            let kind: String
            let thing: Thing
        }

        var shared: [Row] {
            let all: [(String, Thing)] = plans.map { ("Plan", $0) } + challenges.map { ("Challenge", $0) }
                + lists.map { ("Shared list", $0) }
            return all.enumerated().map { Row(id: $0.offset, kind: $0.element.0, thing: $0.element.1) }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(mine, id: \.self) { line in
                        Label(line, systemImage: "minus.circle")
                    }
                } header: {
                    Text("Your things")
                } footer: {
                    Text("Deleted from your account and from this phone. This can't be undone.")
                }

                Section {
                    if loading {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Checking what your friends would lose…").foregroundStyle(Theme.secondaryText)
                        }
                    } else if let losing, !losing.shared.isEmpty {
                        ForEach(losing.shared) { row in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.thing.title).font(.body.weight(.semibold))
                                Text("\(row.kind) · \(row.thing.people == 1 ? "1 other person" : "\(row.thing.people) other people") on it")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                        }
                    } else if couldNotLoad {
                        Text("Couldn't check right now. Anything you host is still cancelled for everyone, and they're told.")
                            .foregroundStyle(Theme.secondaryText)
                    } else {
                        Text("Nothing. You don't host anything other people are on.")
                            .foregroundStyle(Theme.secondaryText)
                    }
                } header: {
                    Text("What your friends lose")
                } footer: {
                    if let losing, !losing.shared.isEmpty {
                        Text("You host these, so they're cancelled or deleted for everyone. Everyone on them gets a notification saying so.")
                    }
                }

                Section {
                    Label {
                        Text(losing?.plus == true
                             ? "You pay for wait. Plus. Apple keeps charging until you cancel it: iPhone Settings › your name › Subscriptions."
                             : "If you pay for wait. Plus, Apple keeps charging until you cancel it: iPhone Settings › your name › Subscriptions.")
                    } icon: {
                        Image(systemName: "creditcard")
                            .foregroundStyle(losing?.plus == true ? Theme.warning : Theme.secondaryText)
                    }
                    .font(.footnote)
                }

                Section {
                    Button("Delete forever", role: .destructive) {
                        dismiss()
                        confirm()
                    }
                    .frame(maxWidth: .infinity)
                    .disabled(loading)
                } footer: {
                    Text(brand: "Apple asks you to confirm next, so wait. is disconnected from your Apple ID too.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Delete your account?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task { await load() }
        }
        .tint(Theme.primary)
    }

    /// "12 plans and to-dos", "3 lists", "2 habits", "5 memories".
    private var mine: [String] {
        let items = store.items.filter { $0.deletedAt == nil }.count
        let lists = store.lists.filter { $0.deletedAt == nil }.count
        let habits = store.habits.filter { $0.deletedAt == nil }.count
        let memories = store.memories.count
        var lines: [String] = []
        lines.append(items == 1 ? "1 plan or to-do" : "\(items) plans and to-dos")
        lines.append(lists == 1 ? "1 list" : "\(lists) lists")
        lines.append(habits == 1 ? "1 habit" : "\(habits) habits")
        if memories > 0 { lines.append(memories == 1 ? "1 thing wait. remembers about you" : "\(memories) things wait. remembers about you") }
        lines.append("Your friends, your friend code and your settings")
        return lines
    }

    private func load() async {
        defer { loading = false }
        do {
            losing = try await ServerCall.get("v1/account/losing", as: Losing.self)
            couldNotLoad = losing == nil
        } catch {
            couldNotLoad = true
        }
    }
}

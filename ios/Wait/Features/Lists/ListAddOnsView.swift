import SwiftUI

/// ••• › List settings (51.7): turn on only what this list needs, all off unless you want them.
/// Up to 3 ratings, each in its own style. Turning one off hides it; nothing is lost.
struct ListAddOnsView: View {
    let list: ItemList

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var addOns: ListAddOns
    @State private var ratingsOn: Bool
    @State private var keepsDone: Bool
    @State private var popsUp: Bool
    @State private var making = false
    @State private var editing: OwnField?
    @State private var settingStages = false
    /// 💲 The budget (59.1): kept on this phone only.
    @State private var budget: String

    init(list: ItemList) {
        self.list = list
        _addOns = State(initialValue: list.features)
        _ratingsOn = State(initialValue: list.features.hasRatings)
        _keepsDone = State(initialValue: list.keepsDone)
        _popsUp = State(initialValue: list.stores != nil)
        _budget = State(initialValue: ListBudget.cents(for: list.id).map { ListPrices.text($0) } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    toggle("📸 Diary", "No checking: each thing keeps its day, newest first. Outfits, a journal, notes.", $addOns.diary)
                    if !addOns.diary {
                    toggle("📒 Keep what's done", "Off: checked things fold away. On: they stay under “Done”.", $keepsDone)
                    }
                    toggle("📍 Pops up at stores", "The list comes up at H-E-B, Target… Pick them on the list.", $popsUp)
                    if store.share(for: list.id) != nil {
                        toggle("💬 Comments", "Everyone on it can say something about each thing.",
                               Binding(get: { addOns.commentsOn }, set: { addOns.comments = $0 }))
                    }
                }

                Section {
                    Button {
                        settingStages = true
                    } label: {
                        HStack {
                            Text("🪜 Stages").foregroundStyle(Theme.text)
                            Spacer()
                            Text(addOns.liveStages.map { $0.map(\.name).joined(separator: " → ") } ?? "Off")
                                .font(.subheadline)
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                } footer: {
                    Text("Like To do → Doing → Done, or Want to read → Reading → Read. The list groups by stage, and a swipe moves a thing along. The same for everyone on it.")
                }

                Section {
                    Toggle(isOn: Binding(get: { ratingsOn }, set: { on in
                        ratingsOn = on
                        if on && addOns.ratings.isEmpty {
                            addOns.ratings = [RatingScale(name: "Rating", style: .stars)]
                        }
                    })) {
                        Label("Rating", systemImage: "star")
                    }
                    if ratingsOn {
                        ForEach($addOns.ratings) { $scale in
                            ratingRow($scale)
                        }
                        .onDelete { addOns.ratings.remove(atOffsets: $0) }
                        if addOns.ratings.count < ListAddOns.maxRatings {
                            Button {
                                addOns.ratings.append(RatingScale(name: "", style: .hearts))
                            } label: {
                                Label("Add a rating", systemImage: "plus")
                                    .font(.subheadline.weight(.semibold))
                            }
                        }
                    }
                } footer: {
                    Text("Up to 3. Each person rates on their own. 👍 Votes: everyone taps what they want, then sort by most votes.")
                }

                Section {
                    ForEach(ListAddOns.AddOn.offered.filter { $0 != .ratings }) { addOn in
                        toggle(addOn.chip, addOn.example,
                               Binding(get: { addOns.has(addOn) }, set: { addOns.set(addOn, $0) }))
                    }
                } header: {
                    Text("What each thing can have")
                } footer: {
                    Text("Change anytime. Off hides it, nothing is lost.")
                }

                if addOns.price {
                    Section {
                        toggle("Show the total at the top", "“$185 so far”",
                               Binding(get: { addOns.priceTotal ?? true }, set: { addOns.priceTotal = $0 }))
                        HStack {
                            Text("Budget")
                            Spacer()
                            TextField("None", text: $budget)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 140)
                        }
                    } header: {
                        Text("💲 Price")
                    } footer: {
                        Text("Nothing asks for a price: open a thing to type one. 🔒 The budget stays on your phone, so people you share with never see it.")
                    }
                }

                ownSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("List settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { save() }
                        .fontWeight(.bold)
                }
            }
            .sheet(isPresented: $making) {
                MakeOwnFieldSheet(canRate: !ratingsOn || addOns.ratings.count < ListAddOns.maxRatings) { made in
                    switch made {
                    case .field(let field):
                        addOns.own.append(field)
                    case .rating(let scale):
                        if !ratingsOn { addOns.ratings = [] }
                        ratingsOn = true
                        addOns.ratings.append(scale)
                    }
                }
            }
            .sheet(isPresented: $settingStages) {
                StagesView(stages: addOns.liveStages) { stages in
                    // Saved right away: no second Done needed. The rest of List settings waits for Done.
                    addOns.stages = stages
                    if let current = store.lists.first(where: { $0.id == list.id }) {
                        var saved = current.features
                        saved.stages = stages
                        store.setAddOns(saved, of: current)
                    }
                }
            }
            .sheet(item: $editing) { field in
                OwnFieldEditor(field: field) { changed in
                    if let at = addOns.own.firstIndex(where: { $0.id == changed.id }) { addOns.own[at] = changed }
                }
            }
        }
        .tint(Theme.primary)
    }

    /// Your own fields (53): tap one to change it, hold and drag to reorder.
    @ViewBuilder private var ownSection: some View {
        let removed = addOns.own.filter(\.removed)
        Section {
            ForEach(addOns.liveOwn) { field in
                Button {
                    editing = field
                } label: {
                    HStack {
                        Text(field.label).foregroundStyle(Theme.text)
                        Spacer()
                        Text(field.kind.title)
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .onMove(perform: moveOwn)
            Button {
                making = true
            } label: {
                Label("Make your own", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
            }
        } header: {
            Text("Your own fields")
        } footer: {
            Text(addOns.liveOwn.isEmpty
                 ? "Name it, and it's a text box. Or a number, money, yes / no, pick one, a date or your own rating."
                 : "Tap one to rename or remove it. Hold and drag to reorder.")
        }
        if !removed.isEmpty {
            Section {
                ForEach(removed) { field in
                    Button {
                        if let at = addOns.own.firstIndex(where: { $0.id == field.id }) { addOns.own[at].removed = false }
                        Haptics.tap()
                    } label: {
                        Label(field.label, systemImage: "arrow.uturn.backward")
                    }
                }
            } header: {
                Text("Removed · tap to bring back")
            } footer: {
                Text("Things kept what you typed in them.")
            }
        }
    }

    /// Moves among the fields that show; removed ones keep their place at the end.
    private func moveOwn(from: IndexSet, to: Int) {
        var live = addOns.liveOwn
        live.move(fromOffsets: from, toOffset: to)
        addOns.own = live + addOns.own.filter(\.removed)
    }

    private func save() {
        var picked = addOns
        if !ratingsOn {
            picked.ratings = []
        } else {
            picked.ratings = picked.ratings.map { scale in
                var named = scale
                let name = scale.name.trimmingCharacters(in: .whitespacesAndNewlines)
                named.name = name.isEmpty ? scale.style.title : name
                return named
            }
        }
        ListBudget.set(picked.price ? ListPrices.parse(budget) : ListBudget.cents(for: list.id), for: list.id)
        // Ratings I had and took off stay on the things; they just don't show.
        // A diary keeps everything (65): nothing is ever checked off to clear.
        store.setFields(picked, keepsDone: keepsDone || picked.diary, popsUp: popsUp, of: list)
        if picked.diary != list.isDiary { DiaryNotifications.sync() }
        Haptics.tap()
        dismiss()
    }

    private func ratingRow(_ scale: Binding<RatingScale>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Name it (Taste, Vibe…)", text: scale.name)
                .font(.body.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(RatingScale.Look.all) { look in
                        let on = look.matches(scale.wrappedValue)
                        Button {
                            scale.wrappedValue.style = look.style
                            scale.wrappedValue.emoji = look.emoji
                            Haptics.tap()
                        } label: {
                            Text(look.chip)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(on ? Theme.primary : Theme.background, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(look.title)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func toggle(_ title: String, _ detail: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

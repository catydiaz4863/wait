import SwiftUI

/// Tap a thing on a shared list (54.2): a little card. Everyone's average and who rated
/// (See all), my own rating, and comments: the newest 2, See more, Say something.
/// Someone who can only look sees the ratings and comments, nothing to change (54.4).
struct ThingCard: View {
    let entryId: String
    let me: String
    let looksOnly: Bool
    /// "You", "Angel".
    let name: (String) -> String
    /// Opens the full editor (not for look-only).
    let onEdit: () -> Void

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var showsAll = false
    @State private var seesRatings = false

    var body: some View {
        NavigationStack {
            if let entry = store.entries.first(where: { $0.id == entryId }),
               let list = store.lists.first(where: { $0.id == entry.listId }) {
                content(entry, list)
            } else {
                Text("This is gone.")
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .tint(Theme.primary)
    }

    private func content(_ entry: ListEntry, _ list: ItemList) -> some View {
        let features = list.features
        let scored = features.ratings.filter { $0.style != .votes }
        let average = ListItems.average(entry, scales: features.ratings, me: me)
        let comments = store.comments(on: entry)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(ListItems.title(entry, quantity: features.quantity))
                        .font(.title2.weight(.heavy))
                    addedLine(entry, features)
                }

                // Stages (55): the same for everyone; change it right here.
                if let stages = features.liveStages {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("🪜 STAGE").font(.caption.weight(.bold)).foregroundStyle(Theme.secondaryText)
                        StagePicker(stages: stages, picked: ListStages.current(entry, in: stages)) { stage in
                            if !looksOnly { store.setStage(entry, stage) }
                        }
                        .disabled(looksOnly)
                    }
                }

                if !scored.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        if let average {
                            Button {
                                seesRatings = true
                            } label: {
                                HStack {
                                    Text(average.text).font(.title3.weight(.heavy)).foregroundStyle(Theme.text)
                                    Text("from \(average.people.count)").font(.subheadline).foregroundStyle(Theme.secondaryText)
                                    Spacer()
                                    RaterStack(people: average.people, name: name, size: 22, limit: 5)
                                    Text("See all ›").font(.subheadline.weight(.bold)).foregroundStyle(Theme.primary)
                                }
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text("No ratings yet").font(.subheadline).foregroundStyle(Theme.secondaryText)
                        }
                        if !looksOnly {
                            ForEach(scored) { scale in
                                RatingPicker(scale: scale, value: Binding(
                                    get: { ListItems.mine(entry.ratings, me: me)[scale.id] ?? 0 },
                                    set: { value in
                                        var mine = ListItems.mine(entry.ratings, me: me)
                                        mine[scale.id] = value > 0 ? value : nil
                                        store.setMyRatings(entry, mine)
                                        Haptics.tap()
                                    }))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(Theme.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                        }
                    }
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if features.commentsOn {
                    CommentsList(comments: comments, me: me, looksOnly: looksOnly, name: name, showsAll: $showsAll)
                }

                // Linked: the plans that picked this one ("Planned · Sat, Brunch with Maya").
                LinkedCard(end: .entry(entry.id), canChange: !looksOnly)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) {
            if features.commentsOn && !looksOnly {
                SayBar(entry: entry) { withAnimation { showsAll = true } }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !looksOnly {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Edit") {
                        dismiss()
                        onEdit()
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }.fontWeight(.bold)
            }
        }
        .navigationDestination(isPresented: $seesRatings) {
            RatingsList(entry: entry, scales: scored, me: me, name: name)
        }
    }

    /// "● Maya added · Susanna Clarke · Kindle".
    private func addedLine(_ entry: ListEntry, _ features: ListAddOns) -> some View {
        let detail = ListItems.ownLine(entry, fields: features.liveOwn) + [ListItems.whereLine(entry)].compactMap { $0 }
        return HStack(spacing: 6) {
            if let by = entry.addedBy {
                Avatar(name: name(by), id: by, size: 20)
                Text(([name(by) == "You" ? "You added" : "\(name(by)) added"] + detail).joined(separator: " · "))
            } else if !detail.isEmpty {
                Text(detail.joined(separator: " · "))
            }
        }
        .font(.subheadline)
        .foregroundStyle(Theme.secondaryText)
    }

    /// "2d", "5h", "now".
    static func ago(_ date: Date, now: Date = Date()) -> String {
        let seconds = max(now.timeIntervalSince(date), 0)
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < 86_400 { return "\(Int(seconds / 3600))h" }
        if seconds < 7 * 86_400 { return "\(Int(seconds / 86_400))d" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

/// See all (54.3): everyone's own rating. Nobody can change someone else's.
struct RatingsList: View {
    let entry: ListEntry
    let scales: [RatingScale]
    let me: String
    let name: (String) -> String

    @Environment(ItemStore.self) private var store

    var body: some View {
        let people = (entry.ratings ?? [:]).filter { _, values in scales.contains { values[$0.id] != nil } }
            .keys.sorted { a, b in
                let mineA = a == me || a == "me", mineB = b == me || b == "me"
                return mineA != mineB ? mineA : name(a) < name(b)
            }
        List {
            Section {
                ForEach(people, id: \.self) { person in
                    HStack(spacing: 10) {
                        Avatar(name: name(person), id: person, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(name(person)).font(.subheadline.weight(.semibold))
                            if let at = store.ratedAt(entry, by: person) {
                                Text(ThingCard.ago(at)).font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        Spacer()
                        Text(scales.compactMap { scale in entry.ratings?[person]?[scale.id].map { scale.text($0) } }
                            .joined(separator: " "))
                    }
                    .listRowBackground(Theme.surface)
                }
            } footer: {
                Text("Only people on the list see this. Nobody can change someone else's rating.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Ratings · \(people.count)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Little circles, stacked (54.1): who rated, without making the row longer.
struct RaterStack: View {
    let people: [String]
    let name: (String) -> String
    var size: CGFloat = 16
    var limit = 3

    var body: some View {
        HStack(spacing: -size * 0.35) {
            ForEach(Array(people.prefix(limit)), id: \.self) { person in
                Avatar(name: name(person), id: person, size: size)
                    .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 1.5))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(people.count) rated")
    }
}

/// 💬 Comments on a thing (54.2): the newest 2, See more, and mine can be deleted.
/// On the thing's card and on an open recipe.
struct CommentsList: View {
    let comments: [ListComment]
    let me: String
    let looksOnly: Bool
    let name: (String) -> String
    @Binding var showsAll: Bool

    @Environment(ItemStore.self) private var store

    var body: some View {
        let shown = showsAll ? comments : Array(comments.suffix(2))
        VStack(alignment: .leading, spacing: 8) {
            Text(comments.isEmpty ? "💬 COMMENTS" : "💬 COMMENTS · \(comments.count)")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.secondaryText)
            if comments.isEmpty {
                Text(looksOnly ? "Nothing said yet." : "Nothing said yet. Be the first.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            if !showsAll, comments.count > 2 {
                Button(comments.count - 2 == 1 ? "See 1 more" : "See \(comments.count - 2) more") {
                    withAnimation { showsAll = true }
                }
                .font(.subheadline.weight(.bold))
                .buttonStyle(.borderless)
                .padding(.leading, 32)
            }
            ForEach(shown) { comment in
                bubble(comment)
            }
        }
    }

    private func bubble(_ comment: ListComment) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Avatar(name: name(comment.by), id: comment.by, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(name(comment.by)).font(.caption.weight(.heavy))
                    Text("· " + ThingCard.ago(comment.createdAt)).font(.caption).foregroundStyle(Theme.secondaryText)
                }
                Text(comment.text).font(.subheadline)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contextMenu {
                if comment.by == me {
                    Button("Delete", role: .destructive) { store.deleteComment(comment) }
                }
            }
        }
    }
}

/// "Say something…" at the bottom, with Send.
struct SayBar: View {
    let entry: ListEntry
    /// In a list row (an open recipe), not pinned to the bottom.
    var inline = false
    /// After a comment is sent (the list opens up to show it).
    var onSent: () -> Void = {}

    @Environment(ItemStore.self) private var store
    @State private var draft = ""

    var body: some View {
        HStack(spacing: 8) {
            TextField("Say something…", text: $draft, axis: .vertical)
                .lineLimit(1...4)
            Button("Send") {
                store.addComment(draft, on: entry)
                draft = ""
                onSent()
                Haptics.tap()
            }
            .fontWeight(.bold)
            .buttonStyle(.borderless)
            .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, inline ? 0 : 16)
        .padding(.bottom, inline ? 0 : 8)
        .background(inline ? Color.clear : Theme.background)
        .onChange(of: draft) { _, text in
            if text.count > ListComment.maxLength { draft = String(text.prefix(ListComment.maxLength)) }
        }
    }
}

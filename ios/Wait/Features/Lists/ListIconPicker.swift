import SwiftUI

/// What sits by a list's name: wait.'s guess, an icon I pick, an emoji, or nothing.
/// Each tap saves right away, so Done just closes.
struct ListIconPicker: View {
    let listId: String

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var tab: Tab = .icon
    @State private var typed = ""
    @FocusState private var typing: Bool

    enum Tab: String, CaseIterable {
        case icon = "Icon"
        case emoji = "Emoji"
        case none = "None"
    }

    /// Apple's SF Symbols to pick from, in rough groups: food, things, places, people.
    static let symbols = [
        "list.bullet", "checklist", "cart", "bag", "basket", "frying.pan", "fork.knife", "cup.and.saucer",
        "wineglass", "birthday.cake", "party.popper", "gift", "sparkles", "star", "heart", "heart.circle",
        "film", "tv", "books.vertical", "book.closed", "music.note", "mic", "gamecontroller", "camera",
        "airplane", "suitcase", "car", "tent", "beach.umbrella", "mappin.and.ellipse", "house", "building.2",
        "tshirt", "comb", "dumbbell", "figure.walk", "cross.case", "leaf", "pawprint", "sun.max",
        "briefcase", "graduationcap", "dollarsign.circle", "lightbulb", "target", "note.text",
        "bubble.left.and.bubble.right", "person.2", "paintpalette", "wrench.and.screwdriver", "flag", "bell",
    ]

    /// Emoji to pick from quickly; any other can be typed.
    static let emojis = [
        "🛒", "🍳", "🍜", "☕️", "🍒", "🎂", "🎉", "🎁", "✨", "❤️", "⭐️", "🔥",
        "🎬", "📚", "🎶", "🎮", "📸", "✈️", "🧳", "🏕️", "🏖️", "📍", "🏡", "👕",
        "💄", "💪", "🪴", "🐶", "🐱", "👶", "💼", "🎓", "💰", "💡", "🎯", "📝",
        "👩🏻‍💻", "💬", "👯", "🎨", "🛠️", "✅",
    ]

    private var list: ItemList? { store.lists.first { $0.id == listId } }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let list {
                    VStack(alignment: .leading, spacing: 18) {
                        preview(list)
                        Picker("Show", selection: $tab) {
                            ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        switch tab {
                        case .icon: icons(list)
                        case .emoji: emojis(list)
                        case .none: noIcon(list)
                        }
                    }
                    .padding()
                }
            }
            .background(Theme.background)
            .navigationTitle("List icon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                guard let list else { return }
                switch list.look {
                case .emoji: tab = .emoji
                case .none: tab = .none
                case .symbol: tab = .icon
                }
            }
        }
    }

    private func preview(_ list: ItemList) -> some View {
        HStack(spacing: 14) {
            ListIcon(list: list)
            Text(list.name)
                .font(.body.weight(.semibold))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .animation(.snappy, value: list.icon)
    }

    private func icons(_ list: ItemList) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                save(nil)
            } label: {
                HStack(spacing: 12) {
                    ListIcon(look: .symbol(list.guessedSymbol), size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("✨ Let wait. pick")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.text)
                        Text("A guess from its name, and it follows when you rename it.")
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    Spacer(minLength: 0)
                    if list.icon == nil {
                        Image(systemName: "checkmark").foregroundStyle(Theme.primary)
                    }
                }
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(list.icon == nil ? .isSelected : [])

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                ForEach(Self.symbols, id: \.self) { symbol in
                    let picked = list.icon == symbol
                    Button {
                        save(symbol)
                    } label: {
                        Image(systemName: symbol)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(picked ? Theme.onPrimary : Theme.onComplementary)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(picked ? Theme.primary : Theme.complementarySoft,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(symbol.replacingOccurrences(of: ".", with: " "))
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
        }
    }

    private func emojis(_ list: ItemList) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Type any emoji", text: $typed)
                .focused($typing)
                .font(.title3)
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onChange(of: typed) { _, text in
                    // Keep only the last emoji typed; letters are ignored.
                    guard let emoji = Self.lastEmoji(in: text) else { return }
                    if typed != emoji { typed = emoji }
                    save(emoji)
                }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                ForEach(Self.emojis, id: \.self) { emoji in
                    let picked = list.icon == emoji
                    Button {
                        typed = ""
                        save(emoji)
                    } label: {
                        Text(emoji)
                            .font(.title2)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(picked ? Theme.primarySoft : Theme.surface,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(picked ? Theme.primary : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
        }
    }

    private func noIcon(_ list: ItemList) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Just the name, nothing beside it. Simple.")
                .font(.subheadline)
                .foregroundStyle(Theme.secondaryText)
            Button {
                save(ItemList.noIcon)
            } label: {
                Text(list.look == ItemList.Look.none ? "✓ No icon" : "Use no icon")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.onPrimary)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Theme.primary, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(list.look == ItemList.Look.none)
        }
    }

    private func save(_ icon: String?) {
        guard var changed = list, changed.icon != icon else { return }
        changed.icon = icon
        store.update(changed)
        Haptics.tap()
    }

    /// The last emoji in what was typed ("abc🍒" → "🍒"), whole: skin tones and joins kept.
    static func lastEmoji(in text: String) -> String? {
        text.reversed().first { character in
            guard let first = character.unicodeScalars.first else { return false }
            return first.properties.isEmojiPresentation
                || (first.properties.isEmoji && character.unicodeScalars.count > 1)
        }.map(String.init)
    }
}

import SwiftUI

/// ▦ One thing in a list's grid (66): its picture across the top with the name under it,
/// or, with no picture, a big card with the name and a peek at it (a recipe's first steps).
/// `corner` sits top right: the stage on a staged list.
struct ListGridCard<Corner: View>: View {
    let entry: ListEntry
    /// Off in View & filter, or nothing to show.
    let showsPicture: Bool
    let details: String?
    let preview: String?
    /// The stage's color on a staged list.
    let tint: Color
    var elsewhere = "on another phone"
    @ViewBuilder let corner: () -> Corner

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 18, style: .continuous) }

    var body: some View {
        Group {
            if showsPicture && entry.photo != nil {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear
                        .aspectRatio(1.2, contentMode: .fit)
                        .overlay {
                            GeometryReader { geo in
                                ListPhotoThumb(entry: entry, width: geo.size.width, height: geo.size.height,
                                               corner: 0, elsewhere: elsewhere)
                            }
                        }
                        .overlay(alignment: .topTrailing) { corner().padding(8) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.text)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.text)
                            .lineLimit(2)
                        if let details {
                            Text(details)
                                .font(.caption)
                                .foregroundStyle(Theme.secondaryText)
                                .lineLimit(2)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 6) {
                        Text(entry.text)
                            .font(.title3.weight(.heavy))
                            .foregroundStyle(Theme.text)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        corner()
                    }
                    if let details {
                        Text(details)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.text.opacity(0.85))
                            .lineLimit(2)
                    }
                    if let preview {
                        Text(preview)
                            .font(.caption)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(5)
                    }
                    Spacer(minLength: 0)
                }
                .padding(13)
                .frame(maxWidth: .infinity, minHeight: 180, alignment: .topLeading)
                .background(tint.opacity(0.14))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.outline))
        .contentShape(shape)
    }
}

/// 🎛 View & filter (66): everything that used to sit between Add and the list, in one sheet.
/// Show as, Sort, Only show, and what grid cards show. Changes apply as you tap.
struct ListOptionsSheet: View {
    let list: ItemList
    let tags: [String]
    let offersGrid: Bool
    /// "Show 5 recipes".
    let shownCount: Int
    @Binding var grid: Bool
    @Binding var order: ListItems.Order
    @Binding var pickedTags: Set<String>
    @Binding var pickedValues: [String: Set<String>]
    @Binding var hiddenParts: Set<ListOptions.CardPart>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let features = list.features
        let orders = ListOptions.orders(list)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("View & filter")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(Theme.text)
                    Spacer()
                    Button("Reset") {
                        withAnimation(.snappy) {
                            order = .usual
                            pickedTags = []
                            pickedValues = [:]
                        }
                        Haptics.tap()
                    }
                    .font(.subheadline.weight(.semibold))
                    .disabled(order == .usual && pickedTags.isEmpty && pickedValues.isEmpty)
                }

                if offersGrid {
                    group("Show as") {
                        Picker("Show as", selection: $grid) {
                            Text("Rows").tag(false)
                            Text("Grid").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                }

                if orders.count > 1 {
                    group("Sort") {
                        FlowLayout(spacing: 6) {
                            ForEach(orders, id: \.self) { option in
                                chip(ListOptions.label(option, list: list), on: order == option) { order = option }
                            }
                        }
                    }
                }

                if !features.filterFields.isEmpty || !tags.isEmpty {
                    group("Only show") {
                        FlowLayout(spacing: 6) {
                            // Pick one and Yes / No are filters on their own (53.5).
                            ForEach(features.filterFields) { field in
                                ForEach(field.kind == .yesNo ? [OwnField.yes] : field.choices, id: \.self) { value in
                                    let on = pickedValues[field.id]?.contains(value) == true
                                    chip(field.kind == .yesNo ? (field.display(value) ?? field.name) : value, on: on) {
                                        var picked = pickedValues[field.id] ?? []
                                        if on { picked.remove(value) } else { picked.insert(value) }
                                        pickedValues[field.id] = picked.isEmpty ? nil : picked
                                    }
                                }
                            }
                            ForEach(tags.prefix(12), id: \.self) { tag in
                                chip("🏷 \(tag)", on: pickedTags.contains(tag)) {
                                    if pickedTags.contains(tag) { pickedTags.remove(tag) } else { pickedTags.insert(tag) }
                                }
                            }
                        }
                    }
                }

                if offersGrid {
                    group("On grid cards") {
                        FlowLayout(spacing: 6) {
                            ForEach(ListOptions.CardPart.allCases) { part in
                                let on = !hiddenParts.contains(part)
                                chip(part.label, on: on) {
                                    if on { hiddenParts.insert(part) } else { hiddenParts.remove(part) }
                                }
                            }
                        }
                    }
                }

                Button {
                    dismiss()
                } label: {
                    Text(shownCount == 1 ? "Show 1 thing" : "Show \(shownCount) things")
                        .font(.body.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
            .padding(20)
        }
        .background(Theme.background)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.caption.weight(.bold))
                .tracking(0.6)
                .foregroundStyle(Theme.secondaryText)
            content()
        }
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
            Haptics.tap()
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(on ? Theme.onPrimary : Theme.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(on ? Theme.primary : Theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? .clear : Theme.border))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

import MapKit
import SwiftUI

/// What opens when I tap something: the details at a glance, the place on a small
/// map, and the few things I'd do from here. Edit opens the editor.
struct ItemDetailView: View {
    let itemId: String
    /// The editor version I first opened, in case it's gone from the list (deleted).
    let fallback: Item
    let onEdit: () -> Void

    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var item: Item { store.items.first { $0.id == itemId } ?? fallback }
    private var isOpen: Bool { item.status == .open || item.status == .waiting }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    whenBlock
                    whereBlock
                    peopleBlock
                    noteBlock
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .safeAreaInset(edge: .bottom) { actions }
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("Close")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Edit", action: onEdit)
                        .fontWeight(.semibold)
                }
            }
        }
        .tint(Theme.primary)
    }

    // MARK: - Parts

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.title)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.text)
                .strikethrough(item.status == .done || item.status == .dropped)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    Text(tag)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Theme.surfaceSecondary, in: Capsule())
                        .foregroundStyle(Theme.text)
                }
            }
        }
    }

    private var tags: [String] {
        var tags = [Self.kindLabel(item.kind)]
        if item.kind == .plan {
            switch item.firmness {
            case .locked: tags.append("🔒 Can't miss")
            case .tentative: tags.append("Maybe")
            case .flexible: break
            }
        }
        tags.append(item.importance == .must ? "Has to happen" : "Nice to have")
        switch item.status {
        case .done: tags.append("Done ✓")
        case .dropped: tags.append("Dropped")
        default: break
        }
        return tags
    }

    private var whenBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            row("calendar", whenText)
            if let rule = item.repeatRule {
                row("repeat", Repeats.describe(rule, start: item.startAt, calendar: .current))
            }
            if let waitingOn = item.waitingOn, !waitingOn.isEmpty {
                row("hourglass", "Waiting on \(waitingOn)")
            }
        }
    }

    @ViewBuilder
    private var whereBlock: some View {
        if let place = item.place {
            VStack(alignment: .leading, spacing: 8) {
                Map(initialPosition: .region(MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
                    latitudinalMeters: 700, longitudinalMeters: 700))) {
                    Marker(place.name, coordinate: CLLocationCoordinate2D(
                        latitude: place.latitude, longitude: place.longitude))
                        .tint(Theme.primary)
                }
                .mapControls { }
                .allowsHitTesting(false)
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                placeLinks
            }
        } else if item.location != nil {
            placeLinks
        }
    }

    @ViewBuilder
    private var placeLinks: some View {
        ForEach(DetailLinks.find(location: item.location, note: nil, place: item.place)) { link in
            DetailLinkRow(link: link)
                .font(.body)
        }
    }

    @ViewBuilder
    private var peopleBlock: some View {
        if let people = item.people, !people.isEmpty {
            row("person.2", people.joined(separator: ", "))
        }
    }

    @ViewBuilder
    private var noteBlock: some View {
        if let note = item.note, !note.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(note)
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                ForEach(DetailLinks.find(location: nil, note: note)) { link in
                    DetailLinkRow(link: link)
                }
            }
        }
    }

    private func row(_ icon: String, _ text: String) -> some View {
        Label {
            Text(text).foregroundStyle(Theme.text)
        } icon: {
            Image(systemName: icon).foregroundStyle(Theme.secondaryText)
        }
    }

    @ViewBuilder
    private var actions: some View {
        HStack(spacing: 10) {
            if isOpen {
                action("Done", "checkmark", prominent: true) { store.complete(item) }
                if item.startAt != nil || item.timePrecision != .none {
                    action("Tomorrow", "arrow.turn.up.right") { store.pushToTomorrow(item) }
                }
                action(item.repeatRule != nil ? "Skip" : "Drop", item.repeatRule != nil ? "forward.end" : "xmark") {
                    store.drop(item)
                }
            } else {
                action("Bring it back", "arrow.uturn.backward", prominent: true) { store.reopen(item) }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func action(_ title: String, _ icon: String, prominent: Bool = false,
                        _ perform: @escaping () -> Void) -> some View {
        Button {
            perform()
            Haptics.success()
            dismiss()
        } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(prominent ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
                .foregroundStyle(prominent ? Theme.onPrimary : Theme.text)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Words

    /// "Mon, Dec 7 · 7:00 – 8:30 PM", "Mon, Dec 7 – Sun, Dec 13", "No date".
    private var whenText: String {
        guard item.timePrecision != .none, let start = item.startAt else { return "No date" }
        let day = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()
        switch item.timePrecision {
        case .range:
            guard let end = item.endAt else { return start.formatted(day) }
            return "\(start.formatted(day)) – \(end.formatted(day))"
        case .exact, .partOfDay:
            let time = ItemFormat.timeOfDay(for: item).map { " · \($0)" } ?? ""
            return start.formatted(day) + time
        case .day, .none:
            return start.formatted(day)
        }
    }

    static func kindLabel(_ kind: Item.Kind) -> String {
        switch kind {
        case .task: return "To-do"
        case .plan: return "Plan"
        case .loop: return "Waiting on"
        case .money: return "Money"
        case .recurring: return "Recurring"
        }
    }
}

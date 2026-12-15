import SwiftUI

// MARK: - Row behavior

/// Every item row works the same everywhere: tap to edit, swipe right for done,
/// swipe left for drop / tomorrow.
struct ItemRowActions: ViewModifier {
    let item: Item
    let store: ItemStore
    let onEdit: () -> Void
    @State private var moveAsk: MoveAgainAsk?
    @State private var showsEvent = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if CalendarMirror.isEvent(item) {
            // From the phone's calendar: read only, its own sheet, nothing to swipe.
            content
                .contentShape(Rectangle())
                .onTapGesture { showsEvent = true }
                .listRowBackground(Theme.surface)
                .sheet(isPresented: $showsEvent) {
                    CalendarEventSheet(item: item)
                        .environment(store)
                }
        } else if Repeats.isProjection(item) {
            // A later one of something that repeats: open the series, nothing to swipe.
            content
                .contentShape(Rectangle())
                .onTapGesture(perform: onEdit)
                .listRowBackground(Theme.surface)
        } else {
            actions(content)
        }
    }

    private func actions(_ content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(perform: onEdit)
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
                        ItemRowActions.complete(item, store: store)
                    } label: {
                        Label("Done", systemImage: "checkmark")
                    }
                    .tint(Theme.doneAction)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if item.status != .done {
                    Button(role: .destructive) {
                        store.drop(item)
                    } label: {
                        // Dropping one that repeats skips it; the next one comes.
                        if item.repeatRule != nil {
                            Label("Skip", systemImage: "forward.end")
                        } else {
                            Label("Drop", systemImage: "xmark")
                        }
                    }
                    .tint(Theme.dropAction)
                    Button {
                        let push = {
                            store.pushToTomorrow(store.items.first { $0.id == item.id } ?? item)
                            Haptics.light()
                        }
                        if let times = store.movesToAskAbout(item) {
                            moveAsk = MoveAgainAsk(item: item, times: times, move: push)
                        } else {
                            push()
                        }
                    } label: {
                        Label("Tomorrow", systemImage: "arrow.right")
                    }
                    .tint(Theme.secondaryAction)
                }
            }
            .listRowBackground(Theme.surface)
            .askBeforeMovingAgain($moveAsk, store: store)
    }

    static func complete(_ item: Item, store: ItemStore) {
        store.complete(item)
        Haptics.success()
    }

    static func toggleDone(_ item: Item, store: ItemStore) {
        if item.status == .done {
            store.reopen(item)
        } else {
            complete(item, store: store)
        }
    }
}

extension View {
    func itemRowActions(_ item: Item, store: ItemStore, onEdit: @escaping () -> Void) -> some View {
        modifier(ItemRowActions(item: item, store: store, onEdit: onEdit))
    }
}

// MARK: - Pieces

/// 🔁 next to the title of something that repeats.
struct RepeatMark: View {
    let item: Item

    var body: some View {
        if let rule = item.repeatRule {
            Image(systemName: "repeat")
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityLabel(Repeats.describe(rule, start: item.startAt, calendar: .current))
        }
    }
}

/// A small graduation cap or briefcase on school and work things. Nothing on personal ones.
struct AreaMark: View {
    let item: Item

    @AppStorage(Areas.enabledKey) private var areasOn = false

    var body: some View {
        if areasOn, let area = item.area, area != .personal {
            Image(systemName: area.symbol)
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityLabel(area.title)
        }
    }
}

/// "Due Sun 11:59 PM · in 4 days · 1 of 3 sessions". Stronger color in the last day.
struct DueTag: View {
    let item: Item
    let now: Date

    @Environment(ItemStore.self) private var store

    var body: some View {
        if let due = item.dueAt, item.status == .open || item.status == .waiting {
            let soon = due.timeIntervalSince(now) < 24 * 3600
            let progress = Deadlines.progress(of: item, among: store.items)
            let parts = [Deadlines.label(due, now: now, calendar: .current),
                         Deadlines.countdown(to: due, now: now, calendar: .current)]
                + (progress.total > 0 ? ["\(progress.done) of \(progress.total) sessions"] : [])
            Label(parts.joined(separator: " · "), systemImage: "flag")
                .font(.caption.weight(.semibold))
                .foregroundStyle(soon ? Theme.urgent : Theme.secondaryText)
        }
    }
}

/// "DEC / 12" tile for plans; with the weekday, "DEC / 16 / WED", so a date reads as a day.
struct DateTile: View {
    let date: Date
    var showsWeekday = false

    var body: some View {
        VStack(spacing: 0) {
            Text(date.formatted(.dateTime.month(.abbreviated)).uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.primary)
            Text(date.formatted(.dateTime.day(.twoDigits)))
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
            if showsWeekday {
                Text(date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(width: 52, height: showsWeekday ? 66 : 56)
        .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.outline))
        .accessibilityElement(children: .combine)
    }
}

/// A small status label: "Waiting", "Owed", "Maybe".
struct Pill: View {
    let text: String
    var strong = false
    /// A "Maybe" plan: the tentative color with a dashed edge, so it reads without color too.
    var tentative = false

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tentative ? Theme.surface : strong ? Theme.primarySoft : Theme.surfaceSecondary, in: Capsule())
            .foregroundStyle(tentative ? Theme.tentative : strong ? Theme.primary : Theme.secondaryText)
            .overlay {
                if tentative {
                    Capsule().strokeBorder(Theme.tentative, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                } else {
                    Capsule().strokeBorder(Theme.outline)
                }
            }
    }
}

/// Bold section title in the home screen's style.
struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.title3.weight(.bold))
            .foregroundStyle(Theme.text)
            .textCase(nil)
            .padding(.leading, -4)
    }
}

/// "3 done today · 9 this week ✨"
enum DoneLabel {
    static func text(today count: Int, week: Int) -> String {
        let today = count == 1 ? "1 done today" : "\(count) done today"
        return week > count ? "\(today) · \(week) this week ✨" : "\(today) ✨"
    }
}

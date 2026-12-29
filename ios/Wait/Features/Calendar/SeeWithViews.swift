import SwiftUI
import UIKit

/// "👥 See with…" (40.1): pick as many friends and circles as I want. Friends who don't
/// share with me can be asked instead.
struct SeeWithPicker: View {
    let onShow: (SeeWith) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(ItemStore.self) private var store
    @State private var friends = Friends.shared
    @State private var picks: SeeWith
    @State private var typed = ""
    @State private var asked: Set<String> = []

    init(start: SeeWith, onShow: @escaping (SeeWith) -> Void) {
        self.onShow = onShow
        _picks = State(initialValue: start)
    }

    private var circles: [FriendCircle] { store.circles.filter { $0.deletedAt == nil } }

    private func fits(_ name: String) -> Bool {
        let typed = typed.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return true }
        return name.localizedStandardContains(typed)
    }

    private var shownFriends: [Friends.Friend] {
        friends.friends
            .filter { fits($0.displayName) }
            .sorted { ($0.theirLevel != .none ? 0 : 1, $0.displayName) < ($1.theirLevel != .none ? 0 : 1, $1.displayName) }
    }

    private var count: Int { picks.people(friends: friends.friends, circles: circles).shown.count }

    var body: some View {
        NavigationStack {
            List {
                if !picks.isEmpty {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(picks.friendIds, id: \.self) { id in
                                    if let friend = friends.friends.first(where: { $0.id == id }) {
                                        SeeWithPill(face: friend, title: friend.displayName) { picks.toggle(friend: id) }
                                    }
                                }
                                ForEach(picks.circleIds, id: \.self) { id in
                                    if let circle = circles.first(where: { $0.id == id }) {
                                        SeeWithPill(face: nil, title: "\(circle.emoji) \(circle.name)") { picks.toggle(circle: id) }
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                Section {
                    TextField("Type a name", text: $typed)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                }
                Section("Friends") {
                    ForEach(shownFriends) { friend in
                        friendRow(friend)
                    }
                }
                let circleRows = circles.filter { fits($0.name) }
                if !circleRows.isEmpty {
                    Section("My circles") {
                        ForEach(circleRows) { circle in
                            circleRow(circle)
                        }
                    }
                }
            }
            .navigationTitle("See your day with…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(count == 1 ? "Show 1 person" : "Show \(count) people") {
                    onShow(picks)
                    dismiss()
                }
                .buttonStyle(FunButtonStyle())
                .disabled(count == 0)
                .opacity(count == 0 ? 0.5 : 1)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .background(Theme.background)
            }
        }
    }

    /// "Free and busy", "Free and busy + work", "Everything", or "Not sharing with you".
    private func sharing(_ level: FreeTime.Level) -> String {
        switch level {
        case .none: "Not sharing with you"
        case .busy: "Free and busy"
        case .work: "Free and busy + work"
        case .all: "Everything"
        }
    }

    @ViewBuilder
    private func friendRow(_ friend: Friends.Friend) -> some View {
        let shares = friend.theirLevel != .none
        let picked = picks.friendIds.contains(friend.id)
        HStack(spacing: 12) {
            Avatar(name: friend.displayName, id: friend.id, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(friend.displayName).font(.body.weight(.semibold))
                Text(sharing(friend.theirLevel))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            if shares {
                Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(picked ? Theme.primary : Theme.secondaryText)
            } else {
                Button(asked.contains(friend.id) ? "Asked" : "Ask") {
                    asked.insert(friend.id)
                    Task { try? await friends.askToSee(.busy, of: friend) }
                }
                .buttonStyle(.borderless)
                .font(.subheadline.weight(.semibold))
                .disabled(asked.contains(friend.id))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            guard shares else { return }
            picks.toggle(friend: friend.id)
            Haptics.tap()
        }
        .accessibilityAddTraits(shares ? .isButton : [])
        .accessibilityValue(picked ? "Picked" : "")
    }

    private func circleRow(_ circle: FriendCircle) -> some View {
        let picked = picks.circleIds.contains(circle.id)
        let names = circle.members.compactMap { id in friends.friends.first { $0.id == id }?.displayName }
        return HStack(spacing: 12) {
            Text(circle.emoji)
                .font(.system(size: 20))
                .frame(width: 36, height: 36)
                .background(Theme.primarySoft, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(circle.name).font(.body.weight(.semibold))
                Text(names.isEmpty ? "Nobody yet" : names.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(picked ? Theme.primary : Theme.secondaryText)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            picks.toggle(circle: circle.id)
            Haptics.tap()
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(picked ? "Picked" : "")
    }
}

/// K4: someone picked (or in a picked circle) who doesn't share with me. They're still
/// shown, with Ask, instead of quietly left out.
struct LeftOutRow: View {
    let people: [Friends.Friend]
    @State private var asked: Set<String> = []

    var body: some View {
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(people) { friend in
                    HStack(spacing: 8) {
                        Avatar(name: friend.displayName, id: friend.id, size: 22)
                        Text("\(friend.displayName) isn’t sharing with you")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                        Spacer(minLength: 8)
                        Button(asked.contains(friend.id) ? "Asked" : "Ask") {
                            asked.insert(friend.id)
                            Task { try? await Friends.shared.askToSee(.busy, of: friend) }
                        }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.borderless)
                        .disabled(asked.contains(friend.id))
                        .accessibilityLabel(asked.contains(friend.id) ? "Asked \(friend.displayName)" : "Ask \(friend.displayName) to share")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
        }
    }
}

/// A picked friend or circle, with ✕ to take it off.
struct SeeWithPill: View {
    let face: Friends.Friend?
    let title: String
    var color: UIColor?
    let remove: () -> Void

    var body: some View {
        Button(action: remove) {
            HStack(spacing: 6) {
                if let face { Avatar(name: face.displayName, id: face.id, size: 22, color: color) }
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(Theme.secondaryText)
            }
            .padding(.leading, face == nil ? 12 : 4)
            .padding(.trailing, 10)
            .frame(height: 32)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.border))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stop showing \(title)")
    }
}

/// 1 or 2 days on screen (40.11), shared with the Calendar header. Remembered.
enum SeeWithLayout {
    static let daysKey = "seeWithDays"
    static let fitsKey = "seeWithFitsDay"
    static let hintKey = "seeWithPinchHintSeen"
}

/// How far the timeline has scrolled down, for the pinned names. Its own object so only
/// the pinned parts redraw while scrolling.
@Observable
private final class SeeScroll {
    var y: CGFloat = 0
}

private struct SeePinned: ViewModifier {
    let scroll: SeeScroll

    func body(content: Content) -> some View {
        content.offset(y: max(0, scroll.y))
    }
}

/// A pinch that knows which way the fingers were apart when it started: sideways
/// changes how many days show, up and down zooms the hours.
struct AxisPinch: UIGestureRecognizerRepresentable {
    enum Event {
        case began(sideways: Bool)
        case changed(scale: CGFloat, sideways: Bool)
        case ended(scale: CGFloat, sideways: Bool)
    }

    let onEvent: (Event) -> Void

    final class Recognizer: UIPinchGestureRecognizer {
        var sideways = false
    }

    func makeUIGestureRecognizer(context: Context) -> Recognizer { Recognizer() }

    func handleUIGestureRecognizerAction(_ recognizer: Recognizer, context: Context) {
        switch recognizer.state {
        case .began:
            if recognizer.numberOfTouches >= 2, let view = recognizer.view {
                let a = recognizer.location(ofTouch: 0, in: view)
                let b = recognizer.location(ofTouch: 1, in: view)
                recognizer.sideways = abs(a.x - b.x) > abs(a.y - b.y) * 1.2
            } else {
                recognizer.sideways = false
            }
            onEvent(.began(sideways: recognizer.sideways))
        case .changed:
            onEvent(.changed(scale: recognizer.scale, sideways: recognizer.sideways))
        case .ended:
            onEvent(.ended(scale: recognizer.scale, sideways: recognizer.sideways))
        case .cancelled, .failed:
            onEvent(.ended(scale: 1, sideways: recognizer.sideways))
        default:
            break
        }
    }
}

/// Days with a column for me and one per person (40.2, 40.4), moving like Week and
/// 3 Day (40.10): up and down through the whole day, swipe a day at a time, pinch up and
/// down to zoom, pinch sideways for 2 days side by side (40.11). I stay in my theme;
/// each friend gets a bright color of their own. Times everyone is free light up, and
/// tapping one opens the New form with the time filled in and them invited (40.3).
struct SeeWithDayView: View {
    @Binding var picks: SeeWith
    /// The first day on screen. Changes as I swipe; set it to move.
    @Binding var day: Date
    let now: Date
    let new: (AddStart) -> Void
    let edit: () -> Void

    @Environment(ItemStore.self) private var store
    @State private var friends = Friends.shared
    @AppStorage(SeeWithLayout.daysKey) private var dayCount = 1
    @AppStorage(SeeWithLayout.fitsKey) private var fitsDay = false
    @AppStorage(SeeWithLayout.hintKey) private var hintSeen = false
    @AppStorage("calendarHourHeight") private var savedHourHeight: Double = 52
    /// The Week view's own hours, if I picked them there.
    @AppStorage("calendarMyHoursStart") private var myHoursStart = -1
    @AppStorage("calendarMyHoursEnd") private var myHoursEnd = -1
    @State private var hourHeight: CGFloat = 52
    @State private var pinching = false
    @State private var pinchBase: CGFloat = 52
    /// The hour in the middle of the screen when a pinch started: it stays there.
    @State private var pinchHour: CGFloat = 0
    @State private var vertical = ScrollPosition(edge: .top)
    @State private var visible: Date?
    @State private var scroll = SeeScroll()
    @State private var positioned = false
    @State private var scrolling = false
    @State private var hintFaded = false

    private let calendar = Calendar.current
    private let gutter: CGFloat = 40
    private static let maxHourHeight: CGFloat = 120

    private var shownDays: Int { dayCount == 2 ? 2 : 1 }
    private var days: [Date] { SeeWith.days(from: now, calendar: calendar) }
    private var circles: [FriendCircle] { store.circles.filter { $0.deletedAt == nil } }
    private var people: (shown: [Friends.Friend], left: [Friends.Friend]) {
        picks.people(friends: friends.friends, circles: circles)
    }

    private var myHours: MyHours {
        if myHoursStart >= 0, myHoursEnd > myHoursStart { return MyHours.clamped(start: myHoursStart, end: myHoursEnd) }
        return MyHours.from(store.schedules)
    }

    /// One thing on a column.
    private struct Piece: Identifiable {
        let id: String
        let start: Date
        let end: Date
        let label: String
        /// For thin columns (2 days): just 💼 or 🎓, else nothing.
        let short: String
        let style: Style
        enum Style { case mine, myWork, busy, work, plan }
    }

    var body: some View {
        let shown = people.shown
        let colors = FriendFace.colors(for: shown.map(\.id))
        let busy = myBusy() + shown.flatMap { friends.freeTimes[$0.id]?.blocks ?? [] }

        VStack(spacing: 8) {
            pills(colors: colors)
            LeftOutRow(people: people.left)
            GeometryReader { geo in
                let groupWidth = max((geo.size.width - gutter) / CGFloat(shownDays), 60)
                let columnWidth = max(groupWidth / CGFloat(shown.count + 1), 12)
                let compact = columnWidth < 46
                let headerHeight: CGFloat = shownDays == 2 ? 46 : 24
                let viewport = geo.size.height
                let fitHeight = max((viewport - headerHeight - 1) / 24, 8)

                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        hourGutter(headerHeight: headerHeight, fitHeight: fitHeight, viewport: viewport)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 0) {
                                ForEach(days, id: \.self) { day in
                                    dayGroup(day, shown: shown, colors: colors, busy: busy, width: groupWidth,
                                             columnWidth: columnWidth, compact: compact, headerHeight: headerHeight)
                                        .id(day)
                                }
                            }
                            .scrollTargetLayout()
                        }
                        .scrollTargetBehavior(.viewAligned)
                        .scrollPosition(id: $visible, anchor: .leading)
                        .onScrollPhaseChange { _, phase in
                            scrolling = phase != .idle
                            if phase == .idle, let first = visible, first != day { day = first }
                        }
                        .scrollDisabled(pinching)
                    }
                }
                .scrollPosition($vertical)
                .scrollDisabled(pinching)
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y + geometry.contentInsets.top
                } action: { _, scrolled in
                    scroll.y = scrolled
                }
                .opacity(positioned ? 1 : 0)
                .onAppear {
                    visible = day
                    hourHeight = fitsDay ? fitHeight : min(max(CGFloat(savedHourHeight), fitHeight), Self.maxHourHeight)
                    if fitsDay {
                        vertical.scrollTo(edge: .top)
                    } else {
                        // Opens at the time it is now (a later day: the morning).
                        let hour = calendar.isDate(day, inSameDayAs: now) ? calendar.component(.hour, from: now) - 1 : 8
                        vertical.scrollTo(y: CGFloat(max(hour, 0)) * hourHeight)
                    }
                    DispatchQueue.main.async {
                        withAnimation(.easeOut(duration: 0.15)) { positioned = true }
                    }
                }
                .onChange(of: fitHeight) { _, height in
                    if fitsDay && !pinching { hourHeight = height }
                    if hourHeight < height { hourHeight = height }
                }
                .contentShape(Rectangle())
                .gesture(AxisPinch { event in
                    pinched(event, fitHeight: fitHeight, viewport: viewport, headerHeight: headerHeight)
                })
            }
        }
        .overlay(alignment: .bottom) {
            if !hintSeen, !hintFaded {
                Button {
                    withAnimation { hintSeen = true }
                } label: {
                    Label("Pinch sideways to see 2 days", systemImage: "arrow.left.and.right")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.inputBorder))
                        .foregroundStyle(Theme.text)
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                }
                .buttonStyle(.plain)
                .padding(.bottom, 110)
                .accessibilityHint("Dismisses this tip")
                .transition(.opacity)
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(6))
            withAnimation(.easeOut(duration: 0.8)) { hintFaded = true }
        }
        .task(id: people.shown.map(\.id)) {
            for friend in people.shown { await friends.loadFree(of: friend) }
        }
        .onChange(of: day) { _, first in
            if !scrolling, visible != first { withAnimation(.snappy) { visible = first } }
        }
        .onChange(of: dayCount) {
            // Same first day after switching between 1 and 2, unless 2 days would run
            // past the week friends share.
            let index = days.firstIndex { calendar.isDate($0, inSameDayAs: day) } ?? 0
            let first = SeeWith.clampedFirst(index, showing: shownDays)
            if first != index, days.indices.contains(first) { day = days[first] }
            visible = day
        }
    }

    // MARK: Pinch and zoom

    private func pinched(_ event: AxisPinch.Event, fitHeight: CGFloat, viewport: CGFloat, headerHeight: CGFloat) {
        switch event {
        case .began(let sideways):
            pinching = true
            if !sideways {
                pinchBase = hourHeight
                pinchHour = max((scroll.y + viewport / 2 - headerHeight) / hourHeight, 0)
            }
        case .changed(let scale, let sideways):
            guard !sideways else { return }
            let height = min(max(pinchBase * scale, fitHeight), Self.maxHourHeight)
            hourHeight = height
            vertical.scrollTo(y: max(headerHeight + pinchHour * height - viewport / 2, 0))
        case .ended(let scale, let sideways):
            pinching = false
            hintSeen = true
            if sideways {
                // Fingers together: 2 days. Apart: back to 1.
                if scale < 0.85, dayCount != 2 {
                    withAnimation(.snappy) { dayCount = 2 }
                    Haptics.light()
                } else if scale > 1.18, dayCount == 2 {
                    withAnimation(.snappy) { dayCount = 1 }
                    Haptics.light()
                }
            } else {
                fitsDay = hourHeight <= fitHeight + 0.5
                if !fitsDay { savedHourHeight = Double(hourHeight) }
            }
        }
    }

    private func fitWholeDay(_ fitHeight: CGFloat) {
        withAnimation(.snappy) {
            fitsDay = true
            hourHeight = fitHeight
        }
        vertical.scrollTo(edge: .top)
        Haptics.light()
    }

    private func showMyHours(viewport: CGFloat, headerHeight: CGFloat, fitHeight: CGFloat) {
        let hours = myHours
        let height = min(max(hours.hourHeight(fitting: viewport - headerHeight), fitHeight), Self.maxHourHeight)
        withAnimation(.snappy) {
            fitsDay = false
            hourHeight = height
        }
        vertical.scrollTo(y: CGFloat(hours.start) * height)
        Haptics.light()
    }

    // MARK: Pieces

    private func pills(colors: [String: UIColor]) -> some View {
        SeeWithPillRow(picks: $picks, circles: circles, colors: colors, edit: edit)
    }

    private func hourGutter(headerHeight: CGFloat, fitHeight: CGFloat, viewport: CGFloat) -> some View {
        let showsEveryHour = hourHeight >= 26
        return ZStack(alignment: .top) {
            VStack(spacing: 0) {
                Color.clear.frame(height: headerHeight)
                ForEach(0..<24, id: \.self) { hour in
                    Text(hour == 0 || (!showsEveryHour && hour % 2 == 1)
                         ? "" : Rhythm.clock(hour * 60).replacingOccurrences(of: " ", with: "\u{2009}"))
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: gutter - 4, height: hourHeight, alignment: .topTrailing)
                        .offset(y: -6)
                }
            }
            // Pinned corner: the same zoom choices as Week, plus 1 or 2 days.
            VStack {
                Menu {
                    Button {
                        fitWholeDay(fitHeight)
                    } label: {
                        Label("Whole day", systemImage: "rectangle.compress.vertical")
                    }
                    Button {
                        showMyHours(viewport: viewport, headerHeight: headerHeight, fitHeight: fitHeight)
                    } label: {
                        Label("My hours · \(myHours.label)", systemImage: "clock")
                    }
                    Divider()
                    Button {
                        withAnimation(.snappy) { dayCount = shownDays == 2 ? 1 : 2 }
                    } label: {
                        Label(shownDays == 2 ? "1 day" : "2 days", systemImage: "rectangle.split.2x1")
                    }
                } label: {
                    Image(systemName: fitsDay ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                        .frame(width: 32, height: min(headerHeight, 32))
                }
                .accessibilityLabel("Zoom and days")
                Spacer(minLength: 0)
            }
            .frame(width: gutter, height: headerHeight)
            .background(Theme.background)
            .modifier(SeePinned(scroll: scroll))
        }
        .frame(width: gutter)
    }

    private func dayGroup(
        _ day: Date, shown: [Friends.Friend], colors: [String: UIColor], busy: [FreeTime.Block],
        width: CGFloat, columnWidth: CGFloat, compact: Bool, headerHeight: CGFloat
    ) -> some View {
        let isToday = calendar.isDate(day, inSameDayAs: now)
        let bands = SeeWith.freeBands(busy: busy, day: day, now: now, calendar: calendar)
        return ZStack(alignment: .top) {
            VStack(spacing: 0) {
                Color.clear.frame(height: headerHeight)
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        ForEach(0..<24, id: \.self) { _ in
                            Rectangle().fill(Theme.border.opacity(0.45)).frame(height: 0.5)
                                .frame(height: hourHeight, alignment: .top)
                        }
                    }
                    HStack(spacing: 0) {
                        column(myPieces(day), day: day, color: nil, width: columnWidth, compact: compact)
                        ForEach(shown) { friend in
                            column(theirPieces(friend, day: day), day: day,
                                   color: colors[friend.id].map { Color(uiColor: $0) }, width: columnWidth, compact: compact)
                        }
                    }
                    ForEach(bands) { band in
                        bandView(band, day: day, friends: shown, width: width, compact: compact)
                    }
                }
                .frame(width: width, height: hourHeight * 24, alignment: .topLeading)
                .background(isToday && shownDays == 2 ? Theme.primarySoft.opacity(0.25) : Color.clear)
            }
            groupHeader(day, shown: shown, colors: colors, columnWidth: columnWidth)
                .frame(width: width, height: headerHeight)
                .background(Theme.background)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.border.opacity(0.6)).frame(height: 0.5) }
                .modifier(SeePinned(scroll: scroll))
        }
        .frame(width: width)
        .overlay(alignment: .leading) {
            if shownDays == 2 { Rectangle().fill(Theme.border).frame(width: 1) }
        }
    }

    /// 1 day: the names. 2 days: the day, then faces (names don't fit).
    private func groupHeader(_ day: Date, shown: [Friends.Friend], colors: [String: UIColor], columnWidth: CGFloat) -> some View {
        VStack(spacing: 4) {
            if shownDays == 2 {
                let isToday = calendar.isDate(day, inSameDayAs: now)
                Text(day.formatted(.dateTime.weekday(.abbreviated).day()) + (isToday ? " · Today" : ""))
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(isToday ? Theme.primary : Theme.text)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 4)
            }
            HStack(spacing: 0) {
                Text("YOU")
                    .foregroundStyle(Theme.primary)
                    .frame(width: columnWidth)
                ForEach(shown) { friend in
                    Group {
                        if shownDays == 2 {
                            Avatar(name: friend.displayName, id: friend.id, size: 18, color: colors[friend.id])
                        } else {
                            Text(friend.displayName.split(separator: " ").first.map(String.init)?.uppercased() ?? "")
                                .foregroundStyle(Color(uiColor: colors[friend.id] ?? FriendFace.color(for: friend.id)))
                        }
                    }
                    .frame(width: columnWidth)
                    .accessibilityLabel(friend.displayName)
                }
                Spacer(minLength: 0)
            }
            .font(.caption2.weight(.heavy))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .padding(.vertical, 4)
    }

    private func y(_ date: Date, on day: Date) -> CGFloat {
        let hours = date.timeIntervalSince(calendar.startOfDay(for: day)) / 3600
        return CGFloat(min(max(hours, 0), 24)) * hourHeight
    }

    private func column(_ pieces: [Piece], day: Date, color: Color?, width: CGFloat, compact: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(pieces) { piece in
                let top = y(piece.start, on: day)
                let height = max(y(piece.end, on: day) - top - 2, 10)
                pieceView(piece, color: color, compact: compact)
                    .frame(width: max(width - (compact ? 2 : 4), 4), height: height, alignment: .topLeading)
                    .offset(x: compact ? 1 : 2, y: top + 1)
            }
        }
        .frame(width: width, height: hourHeight * 24, alignment: .topLeading)
    }

    private func pieceView(_ piece: Piece, color: Color?, compact: Bool) -> some View {
        let fill: Color
        let text: Color
        var outline: Color = .clear
        switch piece.style {
        case .mine: fill = Theme.primarySoft; text = Theme.onPrimarySoft
        case .myWork: fill = Theme.complementary; text = Theme.onComplementary
        case .busy:
            fill = (color ?? Theme.secondaryText).opacity(0.22); text = Theme.text
            outline = (color ?? Theme.secondaryText).opacity(0.6)
        case .work, .plan: fill = color ?? Theme.secondaryText; text = .white
        }
        return Text(compact ? piece.short : piece.label)
            .font(.system(size: compact ? 9 : 10, weight: .semibold))
            .lineLimit(compact ? 1 : 2)
            .foregroundStyle(text)
            .padding(.horizontal, compact ? 2 : 4)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(fill, in: RoundedRectangle(cornerRadius: compact ? 4 : 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: compact ? 4 : 6, style: .continuous).strokeBorder(outline, lineWidth: 1))
            .accessibilityLabel(piece.label)
    }

    private func bandView(_ band: FreeTime.Block, day: Date, friends shown: [Friends.Friend], width: CGFloat,
                          compact: Bool) -> some View {
        let top = y(band.start, on: day)
        let height = max(y(band.end, on: day) - top - 2, 16)
        return Button {
            Haptics.tap()
            new(AddStart(time: band.start, minutes: min(band.minutes, 120),
                         invite: shown.map(\.id), fromCircle: picks.usesCircle,
                         note: SeeWith.formNote(friends: shown.count)))
        } label: {
            Text(compact ? "✨" : SeeWith.freeLabel(friends: shown.count))
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.primary)
                .padding(compact ? 3 : 6)
                .frame(width: width - 4, height: height, alignment: .topLeading)
                .background(Theme.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.primary.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
        }
        .buttonStyle(.plain)
        .offset(x: 2, y: top + 1)
        .accessibilityLabel("\(SeeWith.freeLabel(friends: shown.count)), \(band.start.formatted(date: .abbreviated, time: .shortened)). Make a plan")
    }

    // MARK: What's on the day

    /// Mine, on my phone only: my plans, to-dos and phone calendar by name, my shifts.
    private func myPieces(_ day: Date) -> [Piece] {
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        var out: [Piece] = []
        for item in store.items + store.phoneBusy {
            for busy in Slotting.busyTimes([item], calendar: calendar) where busy.end > dayStart && busy.start < dayEnd {
                let block = FreeTime.Block(start: busy.start, end: busy.end)
                for cut in SeeWith.inDay([block], day: day, calendar: calendar) {
                    out.append(Piece(id: "me-\(item.id)-\(cut.start.timeIntervalSince1970)", start: cut.start, end: cut.end,
                                     label: item.title, short: "", style: .mine))
                }
            }
        }
        for shift in Schedules.blocks(store.typedSchedules, from: dayStart, to: dayEnd, calendar: calendar) {
            let block = FreeTime.Block(start: shift.start, end: shift.end)
            let school = shift.area == .school
            for cut in SeeWith.inDay([block], day: day, calendar: calendar) {
                out.append(Piece(id: "shift-\(shift.scheduleId)-\(cut.start.timeIntervalSince1970)", start: cut.start,
                                 end: cut.end, label: school ? "🎓 School" : "💼 Work", short: school ? "🎓" : "💼",
                                 style: .myWork))
            }
        }
        return out.sorted { $0.start < $1.start }
    }

    /// My busy times for the free bands: everything counts, my phone calendar included.
    private func myBusy() -> [FreeTime.Block] {
        FreeTimeShare.busy(items: store.items, schedules: store.typedSchedules, phone: store.phoneBusy,
                           now: now, calendar: calendar)
    }

    /// Only what they share with me: "Busy", "💼 Work", or a plan's name.
    private func theirPieces(_ friend: Friends.Friend, day: Date) -> [Piece] {
        let blocks = SeeWith.inDay(friends.freeTimes[friend.id]?.blocks ?? [], day: day, calendar: calendar)
        return blocks.map { block in
            let style: Piece.Style = switch block.kind {
            case .busy: .busy
            case .work, .school: .work
            case .plan: block.title == nil ? .busy : .plan
            }
            let short = block.kind == .work ? "💼" : block.kind == .school ? "🎓" : ""
            return Piece(id: "\(friend.id)-\(block.id)", start: block.start, end: block.end, label: block.label,
                         short: short, style: style)
        }
    }
}

/// The people I picked, each with ✕, and + to pick more. On the day view and the month (44).
struct SeeWithPillRow: View {
    @Binding var picks: SeeWith
    let circles: [FriendCircle]
    let colors: [String: UIColor]
    let edit: () -> Void
    @State private var friends = Friends.shared

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(picks.friendIds, id: \.self) { id in
                    if let friend = friends.friends.first(where: { $0.id == id }) {
                        SeeWithPill(face: friend, title: friend.displayName, color: colors[id]) {
                            withAnimation(.snappy) { picks.toggle(friend: id) }
                        }
                    }
                }
                ForEach(picks.circleIds, id: \.self) { id in
                    if let circle = circles.first(where: { $0.id == id }) {
                        SeeWithPill(face: nil, title: "\(circle.emoji) \(circle.name)") {
                            withAnimation(.snappy) { picks.toggle(circle: id) }
                        }
                    }
                }
                Button(action: edit) {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 32, height: 32)
                        .background(Theme.surface, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.border))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.primary)
                .accessibilityLabel("Pick people")
            }
            .padding(.horizontal, 16)
        }
        // A sideways scroll takes all the height it can; keep it to one row of pills.
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 44: See with… in Month. Dots on the days we're free together (only the coming week,
/// which is what friends share), and the picked day's free stretches with + Plan.
/// Worked out on the phone from what's already shared.
struct SeeWithMonthView: View {
    @Binding var picks: SeeWith
    /// The month on screen.
    let month: Date
    @Binding var selected: Date
    let now: Date
    let new: (AddStart) -> Void
    let edit: () -> Void
    /// "See the whole day": the day view, on that day.
    let openDay: (Date) -> Void

    @Environment(ItemStore.self) private var store
    @State private var friends = Friends.shared
    private let calendar = Calendar.current

    private var circles: [FriendCircle] { store.circles.filter { $0.deletedAt == nil } }
    private var people: (shown: [Friends.Friend], left: [Friends.Friend]) {
        picks.people(friends: friends.friends, circles: circles)
    }
    private var shared: [Date] { SeeWith.days(from: now, calendar: calendar) }

    var body: some View {
        let shown = people.shown
        let colors = FriendFace.colors(for: shown.map(\.id))
        let busy = FreeTimeShare.busy(items: store.items, schedules: store.typedSchedules, phone: store.phoneBusy,
                                      now: now, calendar: calendar)
            + shown.flatMap { friends.freeTimes[$0.id]?.blocks ?? [] }
        let dotColor: Color = shown.count == 1
            ? Color(uiColor: colors[shown[0].id] ?? FriendFace.color(for: shown[0].id)) : Theme.primary

        ScrollView {
            VStack(spacing: 12) {
                SeeWithPillRow(picks: $picks, circles: circles, colors: colors, edit: edit)
                LeftOutRow(people: people.left)
                grid(busy: busy, color: dotColor, ready: !shown.isEmpty)
                    .padding(.horizontal, 16)
                legend(color: dotColor, name: shown.count == 1 ? shown[0].displayName : nil)
                    .padding(.horizontal, 20)
                dayCard(busy: busy, shown: shown)
                    .padding(.horizontal, 16)
            }
            .padding(.bottom, 120)
        }
        .task(id: shown.map(\.id)) {
            for friend in shown { await friends.loadFree(of: friend) }
        }
    }

    private func grid(busy: [FreeTime.Block], color: Color, ready: Bool) -> some View {
        let cells = MonthGrid(containing: month, calendar: calendar).cells
        let today = calendar.startOfDay(for: now)
        let lastShared = shared.last ?? today
        return VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(Array(MonthGrid.weekdaySymbols(calendar: calendar).enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                    if let day = cell {
                        let inWeek = day >= today && day <= lastShared
                        let count: Int? = inWeek && ready
                            ? SeeWith.dots(freeMinutes: SeeWith.freeMinutes(busy: busy, day: day, now: now,
                                                                             calendar: calendar))
                            : nil
                        dayCell(day, today: today, after: day > lastShared, dots: count, color: color)
                    } else {
                        Color.clear.frame(height: 50)
                    }
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 4)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func dayCell(_ day: Date, today: Date, after: Bool, dots: Int?, color: Color) -> some View {
        let isToday = calendar.isDate(day, inSameDayAs: now)
        let isSelected = calendar.isDate(day, inSameDayAs: selected)
        return Button {
            Haptics.tap()
            withAnimation(.snappy) { selected = day }
        } label: {
            VStack(spacing: 3) {
                Text(day.formatted(.dateTime.day()))
                    .font(.subheadline.weight(isToday || isSelected ? .bold : .regular))
                    .foregroundStyle(isToday ? Theme.onPrimary : Theme.text)
                    .frame(width: 30, height: 30)
                    .background {
                        if isToday { Circle().fill(Theme.primary) }
                        else if isSelected { Circle().strokeBorder(Theme.primary, lineWidth: 2) }
                    }
                    .opacity(day < today ? 0.35 : 1)
                Group {
                    if let dots, dots > 0 {
                        HStack(spacing: 2) {
                            ForEach(0..<dots, id: \.self) { _ in Circle().fill(color).frame(width: 6, height: 6) }
                        }
                    } else if dots == 0 {
                        Text("busy").font(.system(size: 9)).foregroundStyle(Theme.secondaryText)
                    } else if after {
                        Capsule().fill(Theme.border).frame(width: 14, height: 2)
                    } else {
                        Color.clear
                    }
                }
                .frame(height: 8)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibility(day, dots: dots, after: after))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func accessibility(_ day: Date, dots: Int?, after: Bool) -> String {
        let name = day.formatted(.dateTime.weekday(.wide).month(.wide).day())
        switch dots {
        case .some(0): return name + ", no time together"
        case .some(1): return name + ", a bit of free time together"
        case .some(2): return name + ", some free time together"
        case .some: return name + ", lots of free time together"
        case .none: return after ? name + ", not shared yet" : name
        }
    }

    private func legend(color: Color, name: String?) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 3) { Circle().fill(color).frame(width: 6, height: 6); Text("a bit free") }
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(color).frame(width: 6, height: 6) }
                Text("lots free")
            }
            HStack(spacing: 3) {
                Capsule().fill(Theme.border).frame(width: 12, height: 2)
                Text(name.map { "after \($0)’s week" } ?? "after the shared week")
            }
            Spacer(minLength: 0)
        }
        .font(.caption2)
        .foregroundStyle(Theme.secondaryText)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func dayCard(busy: [FreeTime.Block], shown: [Friends.Friend]) -> some View {
        let day = calendar.startOfDay(for: selected)
        let inWeek = shared.contains { calendar.isDate($0, inSameDayAs: day) }
        let who = shown.count == 1 ? "you and \(shown[0].displayName)" : "everyone"
        VStack(alignment: .leading, spacing: 4) {
            Text(day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) + " · " + who)
                .font(.subheadline.weight(.bold))
                .padding(.bottom, 4)
            if shown.isEmpty {
                Text("Nobody you picked shares their time with you yet.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            } else if !inWeek {
                Text("Friends share their coming week, so there's nothing to show for this day yet.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            } else {
                let bands = SeeWith.freeBands(busy: busy, day: day, now: now, calendar: calendar)
                if bands.isEmpty {
                    Text("No time when you're all free this day.")
                        .font(.footnote).foregroundStyle(Theme.secondaryText)
                }
                ForEach(bands) { band in
                    bandRow(band, shown: shown)
                    if band.id != bands.last?.id { Divider() }
                }
                Button {
                    Haptics.tap()
                    openDay(day)
                } label: {
                    Text("See the whole day ›")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.primary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func bandRow(_ band: FreeTime.Block, shown: [Friends.Friend]) -> some View {
        Button {
            Haptics.tap()
            new(AddStart(time: band.start, minutes: min(band.minutes, 120),
                         invite: shown.map(\.id), fromCircle: picks.usesCircle,
                         note: SeeWith.formNote(friends: shown.count)))
        } label: {
            HStack(spacing: 10) {
                Text("✨").font(.body)
                VStack(alignment: .leading, spacing: 1) {
                    Text(band.start.formatted(date: .omitted, time: .shortened) + " – "
                         + band.end.formatted(date: .omitted, time: .shortened))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    Text(SeeWith.freeLine(minutes: band.minutes, friends: shown.count))
                        .font(.caption)
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
                Text("+ Plan")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.primary)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

import SwiftUI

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

/// One day with a column for me and one per person (40.2, 40.4). I stay in my theme;
/// each friend gets a bright color of their own. Times everyone is free light up, and
/// tapping one opens the New form with the time filled in and them invited (40.3).
struct SeeWithDayView: View {
    @Binding var picks: SeeWith
    @Binding var day: Date
    let now: Date
    let new: (AddStart) -> Void
    let edit: () -> Void

    @Environment(ItemStore.self) private var store
    @State private var friends = Friends.shared

    private let calendar = Calendar.current
    private let hourHeight: CGFloat = 48
    private let gutter: CGFloat = 40
    private var hours: Int { FreeTime.toHour - FreeTime.fromHour }

    private var circles: [FriendCircle] { store.circles.filter { $0.deletedAt == nil } }
    private var people: (shown: [Friends.Friend], left: [Friends.Friend]) {
        picks.people(friends: friends.friends, circles: circles)
    }

    /// One thing on a column.
    private struct Piece: Identifiable {
        let id: String
        let start: Date
        let end: Date
        let label: String
        let style: Style
        enum Style { case mine, myWork, busy, work, plan }
    }

    var body: some View {
        let shown = people.shown
        let colors = FriendFace.colors(for: shown.map(\.id))
        let mine = myPieces()
        let busy = myBusy() + shown.flatMap { friends.freeTimes[$0.id]?.blocks ?? [] }
        let bands = SeeWith.freeBands(busy: busy, day: day, now: now, calendar: calendar)

        VStack(spacing: 8) {
            pills(colors: colors)
            if let note = SeeWith.leftOutNote(people.left.map(\.displayName)) {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
            }
            GeometryReader { geo in
                let width = max((geo.size.width - gutter - 8) / CGFloat(shown.count + 1), 40)
                VStack(spacing: 0) {
                    columnNames(shown, colors: colors, width: width)
                    ScrollView {
                        ZStack(alignment: .topLeading) {
                            hourLines(width: geo.size.width)
                            HStack(spacing: 0) {
                                Color.clear.frame(width: gutter)
                                column(mine, color: nil, width: width)
                                ForEach(shown) { friend in
                                    column(theirPieces(friend), color: colors[friend.id].map { Color(uiColor: $0) }, width: width)
                                }
                            }
                            ForEach(bands) { band in
                                bandView(band, friends: shown, width: width * CGFloat(shown.count + 1))
                            }
                        }
                        .frame(height: hourHeight * CGFloat(hours) + 12, alignment: .top)
                        .padding(.top, 8)
                    }
                }
            }
        }
        .task(id: shown.map(\.id)) {
            for friend in shown { await friends.loadFree(of: friend) }
        }
    }

    // MARK: Pieces

    private func pills(colors: [String: UIColor]) -> some View {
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

    private func columnNames(_ shown: [Friends.Friend], colors: [String: UIColor], width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: gutter, height: 1)
            Text("YOU")
                .foregroundStyle(Theme.primary)
                .frame(width: width)
            ForEach(shown) { friend in
                Text(friend.displayName.split(separator: " ").first.map(String.init)?.uppercased() ?? "")
                    .foregroundStyle(Color(uiColor: colors[friend.id] ?? FriendFace.color(for: friend.id)))
                    .frame(width: width)
            }
            Spacer(minLength: 0)
        }
        .font(.caption2.weight(.heavy))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.bottom, 4)
        // Only as tall as the names, so the hours start right under them.
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.border.opacity(0.6)).frame(height: 0.5) }
    }

    private func hourLines(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            ForEach(0...hours, id: \.self) { index in
                HStack(alignment: .top, spacing: 4) {
                    Text(Rhythm.clock((FreeTime.fromHour + index) * 60))
                        .font(.system(size: 9, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: gutter - 4, alignment: .trailing)
                        .offset(y: -6)
                    Rectangle().fill(Theme.border.opacity(0.45)).frame(height: 0.5)
                }
                .frame(width: width, height: index == hours ? 1 : hourHeight, alignment: .topLeading)
            }
        }
    }

    private func y(_ date: Date) -> CGFloat {
        let open = calendar.date(bySettingHour: FreeTime.fromHour, minute: 0, second: 0, of: day) ?? day
        let hoursIn = date.timeIntervalSince(open) / 3600
        return CGFloat(min(max(hoursIn, 0), Double(hours))) * hourHeight
    }

    private func column(_ pieces: [Piece], color: Color?, width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(pieces) { piece in
                let top = y(piece.start)
                let height = max(y(piece.end) - top - 2, 16)
                pieceView(piece, color: color)
                    .frame(width: width - 4, height: height, alignment: .topLeading)
                    .offset(x: 2, y: top + 1)
            }
        }
        .frame(width: width, height: hourHeight * CGFloat(hours), alignment: .topLeading)
    }

    private func pieceView(_ piece: Piece, color: Color?) -> some View {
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
        return Text(piece.label)
            .font(.system(size: 10, weight: .semibold))
            .lineLimit(2)
            .foregroundStyle(text)
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(fill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(outline, lineWidth: 1))
    }

    private func bandView(_ band: FreeTime.Block, friends shown: [Friends.Friend], width: CGFloat) -> some View {
        let top = y(band.start)
        let height = max(y(band.end) - top - 2, 20)
        return Button {
            Haptics.tap()
            new(AddStart(time: band.start, minutes: min(band.minutes, 120),
                         invite: shown.map(\.id), fromCircle: picks.usesCircle,
                         note: SeeWith.formNote(friends: shown.count)))
        } label: {
            Text(SeeWith.freeLabel(friends: shown.count))
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.primary)
                .padding(6)
                .frame(width: width - 4, height: height, alignment: .topLeading)
                .background(Theme.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.primary.opacity(0.7), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
        }
        .buttonStyle(.plain)
        .offset(x: gutter + 2, y: top + 1)
        .accessibilityLabel("\(SeeWith.freeLabel(friends: shown.count)), \(band.start.formatted(date: .omitted, time: .shortened)). Make a plan")
    }

    // MARK: What's on the day

    /// Mine, on my phone only: my plans, to-dos and phone calendar by name, my shifts.
    private func myPieces() -> [Piece] {
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        var out: [Piece] = []
        for item in store.items + store.phoneBusy {
            for busy in Slotting.busyTimes([item], calendar: calendar) where busy.end > dayStart && busy.start < dayEnd {
                let block = FreeTime.Block(start: busy.start, end: busy.end)
                for cut in SeeWith.onDay([block], day: day, calendar: calendar) {
                    out.append(Piece(id: "me-\(item.id)-\(cut.start.timeIntervalSince1970)", start: cut.start, end: cut.end,
                                     label: item.title, style: .mine))
                }
            }
        }
        for shift in Schedules.blocks(store.typedSchedules, from: dayStart, to: dayEnd, calendar: calendar) {
            let block = FreeTime.Block(start: shift.start, end: shift.end)
            for cut in SeeWith.onDay([block], day: day, calendar: calendar) {
                out.append(Piece(id: "shift-\(shift.scheduleId)-\(cut.start.timeIntervalSince1970)", start: cut.start,
                                 end: cut.end, label: shift.area == .school ? "🎓 School" : "💼 Work", style: .myWork))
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
    private func theirPieces(_ friend: Friends.Friend) -> [Piece] {
        let blocks = SeeWith.onDay(friends.freeTimes[friend.id]?.blocks ?? [], day: day, calendar: calendar)
        return blocks.map { block in
            let style: Piece.Style = switch block.kind {
            case .busy: .busy
            case .work, .school: .work
            case .plan: block.title == nil ? .busy : .plan
            }
            return Piece(id: "\(friend.id)-\(block.id)", start: block.start, end: block.end, label: block.label, style: style)
        }
    }
}

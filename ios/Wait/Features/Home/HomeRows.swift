import SwiftUI

// Rows and small pieces Home (and Calendar, Lists…) show: schedule and plan rows,
// the now line, the progress ring, list lines under a row, waiting rows, time tiles.

/// Opening the chat, and how.
struct CaptureRequest: Identifiable {
    let id = UUID()
    let start: CaptureView.Start
    var screen: ChatScreen = .home
}

// MARK: - Rows

/// Today's schedule: time on the left, a brand-colored line, then the thing.
struct ScheduleRowView: View {
    let item: Item
    let now: Date
    /// Lines from my lists ("🛒 While you're there: conditioner").
    var links: [String] = []
    /// Already over: faded, above the now line.
    var isPast = false
    /// Its time passed and it's still open: one tap says it happened.
    var onDone: (() -> Void)? = nil

    private var phoneColor: Color? { CalendarService.shared.color(of: item).map { Color(hex: $0) } }

    var body: some View {
        HStack(spacing: 12) {
            Text(ItemFormat.scheduleLabel(for: item))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.primary)
                .frame(width: 76, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            RoundedRectangle(cornerRadius: 2)
                .fill(phoneColor ?? (item.kind == .plan ? Theme.primary : Theme.primarySoft))
                .frame(width: phoneColor == nil ? 3 : 4)
                .frame(maxHeight: .infinity)

            // Just the name: tapping the row shows the rest.
            Text(item.title)
                .font(.body.weight(.semibold))
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            // From the phone's calendar: which one.
            if let info = CalendarService.shared.info(of: item) {
                Text("📅 " + CalendarMirror.tag(info))
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Theme.primarySoft.opacity(0.6), in: Capsule())
            }
            // Shared: a small face for whoever else is on it.
            if let share = ItemStore.shared.share(for: item.id), share.isGoing,
               let other = share.others.first(where: { !$0.hasDeclined }) {
                Avatar(name: other.displayName, id: other.id, size: 24)
                    .accessibilityLabel("With \(other.displayName)")
            }
            if waitsForAnswer, let onDone {
                Button(action: onDone) {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 34, height: 34)
                        .background(Theme.primary, in: Circle())
                        .foregroundStyle(Theme.onPrimary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Did \(item.title) happen? Mark it done")
            }
        }
        .fixedSize(horizontal: false, vertical: true)  // the line matches the text's height
        .padding(.vertical, 4)
        // Nothing is done just because its time went by: a plan or to-do that's still
        // open stays plain and asks instead. Only what's finished fades.
        .opacity(isPast && !waitsForAnswer ? 0.45 : 1)
    }

    private var waitsForAnswer: Bool {
        isPast && (item.status == .open || item.status == .waiting)
    }
}

/// An upcoming plan: date tile, title, time and how far away it is.
struct PlanRowView: View {
    let item: Item
    let now: Date
    var links: [String] = []

    var body: some View {
        HStack(spacing: 14) {
            DateTile(date: item.startAt ?? now)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.body.weight(.semibold))
                        .lineLimit(2)
                    if item.firmness == .locked {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(Theme.urgent)
                            .accessibilityLabel("Set time")
                    }
                    RepeatMark(item: item)
                    AreaMark(item: item)
                }
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                LinkLines(lines: links)
            }
            Spacer(minLength: 0)
            if item.firmness == .tentative {
                Pill(text: "Maybe", tentative: true)
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        let when = item.startAt.map { ItemFormat.relativeDay($0, now: now) }
        return [ItemFormat.timeOfDay(for: item), when, item.location.map { "📍 \($0)" }]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// The "now" line in today's timeline.
struct NowLine: View {
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            Text(now.formatted(date: .omitted, time: .shortened))
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Theme.now)
                .frame(width: 76, alignment: .leading)
            Circle().fill(Theme.now).frame(width: 7, height: 7)
            Rectangle().fill(Theme.now.opacity(0.7)).frame(height: 1.5)
        }
        .listRowBackground(Theme.surface)
        .listRowSeparator(.hidden)
        .accessibilityLabel("Now, \(now.formatted(date: .omitted, time: .shortened))")
    }
}

/// "3 of 5 done" as a ring.
struct ProgressRing: View {
    let progress: Today.Progress

    var body: some View {
        ZStack {
            Circle().stroke(Theme.surfaceSecondary, lineWidth: 6)
            Circle()
                .trim(from: 0, to: progress.fraction)
                .stroke(Theme.primary, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.snappy, value: progress.fraction)
            VStack(spacing: 0) {
                Text("\(progress.done)/\(progress.total)")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                Text("done")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .frame(width: 58, height: 58)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progress.label)
    }
}

/// Small accent lines under a row, from my lists.
struct LinkLines: View {
    let lines: [String]

    var body: some View {
        ForEach(lines, id: \.self) { line in
            Text(line)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.onComplementary)
                .lineLimit(2)
        }
    }
}

/// Something I'm waiting on or that's owed, with a status pill.
struct WaitingRowView: View {
    let item: Item
    let now: Date

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.body.weight(.semibold))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 8)
            Pill(text: item.kind == .money ? "Owed" : "Waiting", strong: item.kind == .money)
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        if let who = item.waitingOn, !who.isEmpty { return "On \(who)" }
        if let next = item.nextCheckAt { return "Checking back \(ItemFormat.shortDay(next, now: now))" }
        return "Since \(ItemFormat.shortDay(item.createdAt, now: now))"
    }
}

/// The clock time of "Up next", in my phone's 12/24-hour setting: "7:30" over "PM", or "19:30".
struct TimeTile: View {
    let date: Date

    var body: some View {
        let parts = date.formatted(date: .omitted, time: .shortened)
            .split(whereSeparator: \.isWhitespace).map(String.init)
        let clock = parts.first { $0.contains(where: \.isNumber) } ?? ""
        let marker = parts.filter { !$0.contains(where: \.isNumber) }.joined(separator: " ")
        VStack(spacing: 1) {
            Text(clock)
                .font(.system(.title3, design: .rounded).weight(.bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if !marker.isEmpty {
                Text(marker.uppercased())
                    .font(.caption2.weight(.heavy))
                    .opacity(0.8)
            }
        }
        .foregroundStyle(Theme.onComplementary)
        .padding(.horizontal, 6)
        .frame(width: 70, height: 58)
        .background(Theme.complementary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.outline))
    }
}

/// Home's "THU / 10": today, big and in the theme color, so it's never in doubt.
struct TodayTile: View {
    let date: Date

    var body: some View {
        VStack(spacing: 0) {
            Text(date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                .font(.footnote.weight(.bold))
                .tracking(1)
            Text(date.formatted(.dateTime.day()))
                .font(.system(size: 36, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .foregroundStyle(Theme.onPrimary)
        .frame(width: 72, height: 78)
        .background(Theme.primary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
    }
}

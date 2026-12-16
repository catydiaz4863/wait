import SwiftUI

/// How often the wrap comes, and the vibes I've had. Kept on this phone only.
enum WrapSettings {
    enum Frequency: String, CaseIterable, Identifiable {
        case weeklyAndMonthly, monthly, off
        var id: String { rawValue }

        var title: String {
            switch self {
            case .weeklyAndMonthly: return "Weekly mini + monthly big"
            case .monthly: return "Monthly only"
            case .off: return "No wrap, just the badge"
            }
        }

        var detail: String {
            switch self {
            case .weeklyAndMonthly: return "Sunday night: a few quick cards. The 1st of the month: the full wrap."
            case .monthly: return "One big wrap on the 1st. Less often, more exciting."
            case .off: return "Your vibe quietly updates on your profile."
            }
        }
    }

    static let frequencyKey = "wrapFrequency"
    /// "Show my vibe to friends": off by default.
    static let showFriendsKey = "wrapShowFriends"
    private static let historyKey = "wrapHistory"

    static var frequency: Frequency {
        Frequency(rawValue: UserDefaults.standard.string(forKey: frequencyKey) ?? "") ?? .weeklyAndMonthly
    }

    struct Past: Codable, Equatable, Identifiable {
        var key: String
        var label: String
        var vibe: Wrap.Vibe
        var monthly: Bool
        var at: Date
        var id: String { key }
    }

    /// Newest first, at most a year's worth.
    static var history: [Past] {
        guard let data = UserDefaults.standard.data(forKey: historyKey),
              let list = try? JSONDecoder().decode([Past].self, from: data) else { return [] }
        return list.sorted { $0.at > $1.at }
    }

    static func remember(_ result: Wrap.Result, calendar: Calendar = .current) {
        guard !result.stats.isEmpty else { return }
        var list = history.filter { $0.key != result.period.key }
        let monthly: Bool
        if case .month = result.period { monthly = true } else { monthly = false }
        list.insert(Past(key: result.period.key, label: result.period.label(calendar: calendar), vibe: result.vibe,
                         monthly: monthly, at: result.period.start), at: 0)
        if let data = try? JSONEncoder().encode(Array(list.sorted { $0.at > $1.at }.prefix(66))) {
            UserDefaults.standard.set(data, forKey: historyKey)
        }
        if UserDefaults.standard.bool(forKey: showFriendsKey) { Task { await shareBadge() } }
    }

    /// The badge: this month's vibe once there is one, else the latest week's.
    static var badge: Past? {
        history.first
    }

    static func forget() {
        UserDefaults.standard.removeObject(forKey: historyKey)
        UserDefaults.standard.removeObject(forKey: frequencyKey)
        UserDefaults.standard.removeObject(forKey: showFriendsKey)
    }

    /// Friends see my latest vibe only while the switch is on; off clears it on the server.
    @MainActor
    static func shareBadge() async {
        let on = UserDefaults.standard.bool(forKey: showFriendsKey)
        guard Friends.shared.isAvailable else { return }
        let badge = on ? WrapSettings.badge : nil
        try? await Friends.shared.setVibe(badge?.vibe, label: badge?.label ?? "")
    }

    /// The wrap to show now: last week's, or last month's.
    static func latest(monthly: Bool, now: Date = Date(), calendar: Calendar = .current) -> Wrap.Result {
        let store = ItemStore.shared
        let period = monthly ? Wrap.lastMonth(before: now, calendar: calendar) : Wrap.lastWeek(before: now, calendar: calendar)
        return Wrap.result(period, items: store.items, habitChecks: store.habitChecks, now: now, calendar: calendar)
    }
}

// MARK: - The wrap itself

/// A few story cards: the numbers, the reveal, and what changed (with Share).
struct WrapView: View {
    let monthly: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var result: Wrap.Result?

    var body: some View {
        Group {
            if let result {
                if result.stats.isEmpty {
                    empty(result)
                } else {
                    TabView(selection: $page) {
                        numbers(result).tag(0)
                        reveal(result).tag(1)
                        change(result).tag(2)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .overlay(alignment: .top) { dots(3) }
                }
            } else {
                ProgressView()
            }
        }
        .ignoresSafeArea(edges: .bottom)
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.2), in: Circle())
            }
            .padding(.top, 28)
            .padding(.trailing, 16)
            .accessibilityLabel("Close")
        }
        .onAppear {
            let latest = WrapSettings.latest(monthly: monthly)
            result = latest
            WrapSettings.remember(latest)
        }
    }

    private func dots(_ count: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { index in
                Capsule().fill(.white.opacity(index <= page ? 1 : 0.35)).frame(height: 3)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    private func card<Content: View>(_ colors: [Color], @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) { content() }
            .padding(.horizontal, 24)
            .padding(.top, 80)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(.white)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func stat(_ emoji: String, _ big: String, _ small: String) -> some View {
        HStack(spacing: 12) {
            Text(emoji).font(.system(size: 30))
            VStack(alignment: .leading, spacing: 0) {
                Text(big).font(.title2.weight(.heavy))
                Text(small).font(.subheadline).opacity(0.85)
            }
            Spacer()
        }
        .padding(14)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
    }

    private func numbers(_ result: Wrap.Result) -> some View {
        let stats = result.stats
        return card([Color(red: 0.62, green: 0.37, blue: 0.42), Color(red: 0.89, green: 0.61, blue: 0.24)]) {
            Text("\(result.period.label(calendar: .current)) · your \(monthly ? "month" : "week")")
                .font(.subheadline).opacity(0.85)
            Text(stats.done >= 5 ? "You got stuff done. 🎉" : "Here's your \(monthly ? "month" : "week"). ✨")
                .font(.system(size: 38, weight: .heavy))
            stat("✅", "\(stats.done)", stats.done == 1 ? "thing done" : "things done")
            if let person = stats.topPerson {
                stat("💕", "\(person.times) times", "you saw \(person.name)")
            } else if stats.plans > 0 {
                stat("📅", "\(stats.plans)", stats.plans == 1 ? "plan" : "plans")
            }
            if let place = stats.topPlace { stat("📍", place, "your top spot") }
            if let day = stats.busiestWeekday {
                stat("🔥", Wrap.weekdayName(day, calendar: .current), "your busiest day")
            }
            Spacer()
            Text("Swipe to keep going →").font(.footnote).opacity(0.8).frame(maxWidth: .infinity)
        }
    }

    private func reveal(_ result: Wrap.Result) -> some View {
        card([Color(red: 0.42, green: 0.31, blue: 0.63), Color(red: 0.79, green: 0.42, blue: 0.62)]) {
            Spacer()
            Text("This \(monthly ? "month" : "week") you were…").font(.headline).opacity(0.9).frame(maxWidth: .infinity)
            Text(result.vibe.emoji).font(.system(size: 110)).frame(maxWidth: .infinity)
            Text(result.vibe.name).font(.system(size: 36, weight: .heavy)).frame(maxWidth: .infinity)
            Text(result.vibe.why(result.stats))
                .font(.body).opacity(0.92).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            if let bonus = result.stats.bonus {
                Text("Also: \(bonus.label)")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.white.opacity(0.18), in: Capsule())
                    .frame(maxWidth: .infinity)
            }
            Spacer()
        }
    }

    private func change(_ result: Wrap.Result) -> some View {
        card([Color(red: 0.24, green: 0.48, blue: 0.42), Color(red: 0.48, green: 0.70, blue: 0.48)]) {
            Spacer()
            Text(monthly ? "Last month → this month" : "Last week → this week")
                .font(.headline).opacity(0.9).frame(maxWidth: .infinity)
            if let last = result.last, last != result.vibe {
                Text("\(last.emoji) → \(result.vibe.emoji)").font(.system(size: 64)).frame(maxWidth: .infinity)
                Text("\(last.name) → \(result.vibe.name)")
                    .font(.title2.weight(.heavy)).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            } else {
                Text(result.vibe.emoji).font(.system(size: 64)).frame(maxWidth: .infinity)
                Text(result.last == nil ? "Your first wrap!" : "Still \(result.vibe.name). Love that for you.")
                    .font(.title2.weight(.heavy)).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
            Spacer()
            ShareLink(item: shareImage(result),
                      preview: SharePreview("My wait. wrap", image: shareImage(result))) {
                Text("Share my wrap")
                    .font(.headline)
                    .foregroundStyle(Color(red: 0.24, green: 0.48, blue: 0.42))
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(.white, in: Capsule())
            }
            Button("Done") { dismiss() }
                .font(.subheadline)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
        }
    }

    private func empty(_ result: Wrap.Result) -> some View {
        card([Color(red: 0.42, green: 0.31, blue: 0.63), Color(red: 0.79, green: 0.42, blue: 0.62)]) {
            Spacer()
            Text("🌿").font(.system(size: 90)).frame(maxWidth: .infinity)
            Text("A quiet \(monthly ? "month" : "week")").font(.title.weight(.heavy)).frame(maxWidth: .infinity)
            Text("Rest counts too. Your next wrap will have more to show.")
                .multilineTextAlignment(.center).opacity(0.9).frame(maxWidth: .infinity)
            Spacer()
        }
    }

    /// Just the vibe: no titles, places or people, so it's safe to post.
    @MainActor
    private func shareImage(_ result: Wrap.Result) -> Image {
        let card = VStack(spacing: 10) {
            Text("My \(monthly ? "month" : "week") on wait.").font(.headline).opacity(0.9)
            Text(result.vibe.emoji).font(.system(size: 120))
            Text(result.vibe.name).font(.system(size: 40, weight: .heavy))
            Text("\(result.stats.done) things done ✨").font(.title3.weight(.semibold))
        }
        .foregroundStyle(.white)
        .frame(width: 360, height: 480)
        .background(LinearGradient(colors: [Color(red: 0.42, green: 0.31, blue: 0.63), Color(red: 0.79, green: 0.42, blue: 0.62)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) } ?? Image(systemName: "sparkles")
    }
}

// MARK: - Settings and history

struct WrapSettingsView: View {
    @AppStorage(WrapSettings.frequencyKey) private var frequency = WrapSettings.Frequency.weeklyAndMonthly.rawValue
    @AppStorage(WrapSettings.showFriendsKey) private var showFriends = false
    @State private var showing: Bool?
    private let history = WrapSettings.history

    var body: some View {
        Form {
            Section {
                ForEach(WrapSettings.Frequency.allCases) { option in
                    Button {
                        frequency = option.rawValue
                        NotificationScheduler.shared.reschedule(items: ItemStore.shared.items)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title).foregroundStyle(Theme.text)
                                Text(option.detail).font(.footnote).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            if frequency == option.rawValue {
                                Image(systemName: "checkmark").foregroundStyle(Theme.primary).fontWeight(.semibold)
                            }
                        }
                    }
                }
            } header: {
                Text("How often")
            } footer: {
                Text("The wrap is the only notification with counts and stats. That's its whole job.")
            }

            if Friends.shared.isAvailable {
                Section {
                    Toggle("Show my vibe to friends", isOn: $showFriends)
                        .onChange(of: showFriends) { Task { await WrapSettings.shareBadge() } }
                } footer: {
                    Text("Off by default. Friends see just your vibe, like \"🦋 Social Butterfly · December\". Never what you did.")
                }
            }

            Section {
                Button("🎁 See last week's wrap") { showing = false }
                Button("🎁 See last month's wrap") { showing = true }
            }

            if !history.isEmpty {
                Section("Your vibes") {
                    ForEach(history.prefix(12)) { past in
                        LabeledContent {
                            Text(past.label)
                        } label: {
                            Text("\(past.vibe.emoji) \(past.vibe.name)")
                        }
                    }
                }
            }

            Section {
                ForEach(Wrap.Vibe.allCases, id: \.self) { vibe in
                    HStack(spacing: 12) {
                        Text(vibe.emoji).font(.title2).frame(width: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(vibe.name).font(.body.weight(.semibold))
                            Text(vibe.detail).font(.footnote).foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
            } header: {
                Text("All the vibes")
            } footer: {
                Text("Worked out on your phone from your own plans. Always a compliment, never a guilt trip. Bonus tags: ☀️ Early Bird, 🌙 Night Owl.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Your wrap")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: Binding(
            get: { showing.map { WrapRequest(monthly: $0) } },
            set: { showing = $0?.monthly })) { request in
            WrapView(monthly: request.monthly)
        }
    }
}

struct WrapRequest: Identifiable, Equatable {
    var monthly: Bool
    var id: Bool { monthly }
}

/// "🦋 Social Butterfly · December" under my name on You, centered. Tap for the wrap
/// settings (a sheet: a link in a list row would stretch it and add an arrow).
struct VibeBadge: View {
    @State private var showsSettings = false

    var body: some View {
        if let badge = WrapSettings.badge {
            Button {
                showsSettings = true
            } label: {
                Text("\(badge.vibe.emoji) \(badge.vibe.name) · \(badge.label)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.onPrimarySoft)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Theme.primarySoft, in: Capsule())
            }
            .buttonStyle(.borderless)
            .sheet(isPresented: $showsSettings) {
                NavigationStack {
                    WrapSettingsView()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { showsSettings = false }
                            }
                        }
                }
            }
        }
    }
}

import SwiftUI
import UserNotifications

/// The swipe-through on first launch: one card per feature, pictures made from the
/// app's own pieces. Skip any time; replay from You → How wait. works.
struct OnboardingView: View {
    static let seenKey = "onboardingSeen"

    @Environment(\.dismiss) private var dismiss
    @AppStorage(OnboardingView.seenKey) private var seen = false
    @State private var page = 0
    @State private var notifications: UNAuthorizationStatus = .notDetermined
    @Bindable private var theme = ThemeSettings.shared

    private let count = 8

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < count - 1 {
                    Button("Skip") { finish() }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            .frame(height: 44)
            .padding(.horizontal, 20)

            TabView(selection: $page) {
                card(0, "wait.", "For people who don't plan.") {
                    WelcomePicture()
                }
                card(1, "Say it. wait. schedules it.", "Type, talk, or send a photo.") {
                    ChatPicture()
                }
                card(2, "One thing at a time", "What's next is always on top.") {
                    DayPicture()
                }
                card(3, "Habits, not homework", "Counted by the week. No streaks to lose.") {
                    HabitsPicture()
                }
                card(4, "It checks in", "Answer right from your lock screen.") {
                    NotificationPicture()
                }
                card(5, "See your time", "Pinch to fit your whole day.") {
                    CalendarPicture()
                }
                card(6, "Lists & places", "Your list pops up at the store.") {
                    ListsPicture()
                }
                card(7, "Make it yours", "Pick your colors. Change it any time in Settings.") {
                    themePicker
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(.easeInOut, value: page)

            dots
                .padding(.bottom, 16)

            VStack(spacing: 10) {
                if page == count - 1 && notifications == .notDetermined {
                    Button {
                        Task {
                            _ = await NotificationManager.shared.requestPermission()
                            notifications = await NotificationManager.shared.authorizationStatus()
                        }
                    } label: {
                        Label("Turn on notifications", systemImage: "bell.badge")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .foregroundStyle(Theme.text)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    if page < count - 1 { page += 1 } else { finish() }
                } label: {
                    Text(page < count - 1 ? "Next" : "Let's go")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .foregroundStyle(Theme.onPrimary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
        .background(Theme.background.ignoresSafeArea())
        .task { notifications = await NotificationManager.shared.authorizationStatus() }
    }

    private func card<Picture: View>(_ index: Int, _ title: String, _ text: String,
                                     @ViewBuilder picture: () -> Picture) -> some View {
        VStack(spacing: 24) {
            Spacer(minLength: 0)
            picture()
                .frame(maxWidth: .infinity)
                .modifier(RiseIn(active: page == index))
            VStack(spacing: 10) {
                Text(title)
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
                Text(text)
                    .font(.body)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .tag(index)
    }

    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == page ? Theme.primary : Theme.border)
                    .frame(width: index == page ? 20 : 8, height: 8)
            }
        }
        .animation(.easeInOut, value: page)
        .accessibilityElement()
        .accessibilityLabel("Page \(page + 1) of \(count)")
    }

    /// Ten themes: scrolls inside the card.
    private var themePicker: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(Theme.Name.allCases) { name in
                    ThemeOption(name: name, isSelected: theme.choice == name) {
                        theme.choice = name
                        Haptics.light()
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .frame(maxHeight: 330)
        .scrollIndicators(.visible)
    }

    /// Done or skipped: don't show it again, and ask for notifications if it never did.
    private func finish() {
        seen = true
        Haptics.success()
        dismiss()
        Task {
            if await NotificationManager.shared.authorizationStatus() == .notDetermined {
                _ = await NotificationManager.shared.requestPermission()
            }
        }
    }
}

// MARK: - Pictures (made from the app's own look)

private struct WelcomePicture: View {
    var body: some View {
        Text("wait.")
            .font(.system(size: 76, weight: .bold))
            .foregroundStyle(Theme.primary)
            .padding(.vertical, 36)
            .frame(maxWidth: .infinity)
            .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
    }
}

private struct Bubble: View {
    let text: String
    var fromMe = false

    var body: some View {
        HStack {
            if fromMe { Spacer(minLength: 40) }
            Text(text)
                .font(.subheadline)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(fromMe ? Theme.primary : Theme.surface,
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .foregroundStyle(fromMe ? Theme.onPrimary : Theme.text)
            if !fromMe { Spacer(minLength: 40) }
        }
    }
}

private struct ChatPicture: View {
    var body: some View {
        VStack(spacing: 10) {
            Bubble(text: "dentist friday at 3 and need eggs", fromMe: true)
            Bubble(text: "Added the dentist Friday at 3 PM and eggs to Groceries")
            HStack(spacing: 14) {
                ForEach(["keyboard", "mic.fill", "camera.fill"], id: \.self) { icon in
                    Image(systemName: icon)
                        .font(.title3)
                        .frame(width: 52, height: 52)
                        .background(Theme.primarySoft, in: Circle())
                        .foregroundStyle(Theme.onPrimarySoft)
                }
            }
            .padding(.top, 6)
        }
    }
}

private struct TutorialPill: View {
    let text: String
    let icon: String
    var prominent = false

    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(prominent ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
            .foregroundStyle(prominent ? Theme.onPrimary : Theme.text)
    }
}

private struct DayPicture: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("UP NEXT · IN 20 MIN")
                    .font(.caption.weight(.bold))
                    .tracking(0.6)
                Text("Call the landlord")
                    .font(.title3.weight(.bold))
                Text("Then: rent is due at 5 PM")
                    .font(.subheadline)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.primary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .foregroundStyle(Theme.onPrimary)
            HStack(spacing: 8) {
                TutorialPill(text: "Done", icon: "checkmark", prominent: true)
                TutorialPill(text: "Tomorrow", icon: "arrow.turn.up.right")
                TutorialPill(text: "Drop it", icon: "xmark")
            }
            Bubble(text: "What should I do now?", fromMe: true)
        }
    }
}

private struct HabitsPicture: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Bubble(text: "I want to read more", fromMe: true)
            Bubble(text: "Made Read a habit, 4× a week")
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("🏋️ Gym 2/3")
                    Text("📖 Read 1/4")
                    Text("🪴 Plants 5/7")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.text)
                Label("Gym: usually Mon, Wed 6 PM", systemImage: "clock")
                    .font(.caption)
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

private struct CalendarPicture: View {
    private let days = ["Wed", "Thu", "Fri"]

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(["Month", "Week", "3 Day"], id: \.self) { mode in
                    Text(mode)
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(mode == "3 Day" ? Theme.primary : Theme.surfaceSecondary, in: Capsule())
                        .foregroundStyle(mode == "3 Day" ? Theme.onPrimary : Theme.text)
                }
            }
            HStack(alignment: .top, spacing: 6) {
                column("Wed", [(0, 2, "Team meeting", true), (3, 2, "Laundry", false)])
                column("Thu", [(1, 4, "Work", nil)])
                column("Fri", [(2, 2, "Haircut", true)])
            }
            .frame(height: 150)
        }
    }

    /// A day: blocks as (start row, rows, title, plan?); nil = work hours.
    private func column(_ day: String, _ blocks: [(Int, Int, String, Bool?)]) -> some View {
        VStack(spacing: 4) {
            Text(day)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 10).fill(Theme.surface)
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    Text(block.2)
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(2)
                        .padding(5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .frame(height: CGFloat(block.1) * 20)
                        .background(fill(block.3), in: RoundedRectangle(cornerRadius: 6))
                        .overlay {
                            if block.3 == false {
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(Theme.primary, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                            }
                        }
                        .foregroundStyle(ink(block.3))
                        .padding(.horizontal, 4)
                        .offset(y: 6 + CGFloat(block.0) * 20)
                }
            }
        }
    }

    private func fill(_ plan: Bool?) -> Color {
        switch plan {
        case true?: return Theme.primary
        case false?: return Theme.surface
        case nil: return Theme.complementary
        }
    }

    private func ink(_ plan: Bool?) -> Color {
        switch plan {
        case true?: return Theme.onPrimary
        case false?: return Theme.text
        case nil: return Theme.onComplementary
        }
    }
}

private struct NotificationPicture: View {
    var body: some View {
        VStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("wait.")
                        .font(.caption2.weight(.bold))
                        .padding(4)
                        .background(Theme.primarySoft, in: RoundedRectangle(cornerRadius: 5))
                        .foregroundStyle(Theme.onPrimarySoft)
                    Text("now")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondaryText)
                }
                Text("Pay Priya back $40")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                Text("Still open. Settled yet?")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            ForEach(["Settled ✓", "Not yet", "Drop it"], id: \.self) { action in
                Text(action)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Theme.surface.opacity(0.8), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .foregroundStyle(action == "Drop it" ? Theme.error : Theme.text)
            }
        }
    }
}

private struct ListsPicture: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "cart")
                    .font(.title2)
                    .foregroundStyle(Theme.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("At Costco")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    Text("eggs, milk, paper towels")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            HStack(spacing: 8) {
                ForEach(["To try", "Gift ideas", "Packing"], id: \.self) { list in
                    Text(list)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Theme.complementarySoft, in: Capsule())
                        .foregroundStyle(Theme.onComplementary)
                }
            }
        }
    }
}

private struct WakeUpPicture: View {
    var body: some View {
        VStack(spacing: 10) {
            Label("Doctor at 8:30 · not your usual alarm", systemImage: "alarm.fill")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.primarySoft, in: Capsule())
                .foregroundStyle(Theme.onPrimarySoft)
            Bubble(text: "Good morning! Doctor at 8:30. You up?")
            Bubble(text: "I'm up", fromMe: true)
            Bubble(text: "You're moving, nice. What are you wearing today?")
        }
    }
}

/// The picture slides up into place each time its card comes on screen, so the
/// picture does the explaining (still for Reduce Motion).
private struct RiseIn: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .offset(y: shown || reduceMotion ? 0 : 24)
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear { if active { show() } }
            .onChange(of: active) { _, isActive in
                if isActive { show() } else { shown = false }
            }
    }

    private func show() {
        withAnimation(.spring(duration: 0.6).delay(0.1)) { shown = true }
    }
}

import SwiftUI

/// Four one-tap questions after signing in, so wait. fits how you are. Also opened from
/// Profile → About you to change the answers.
struct SetupView: View {
    @Environment(ItemStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var answers: SetupAnswers
    @State private var step = 0
    /// Opened from Profile: starts from your answers and can be closed.
    private let isChanging: Bool

    init(changing: Bool = false) {
        isChanging = changing
        var answers = SetupAnswers.current()
        if !changing { answers.starters = [] }
        _answers = State(initialValue: answers)
    }

    private let count = 4

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if step > 0 {
                    Button {
                        step -= 1
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("Back")
                }
                Spacer()
                if isChanging {
                    Button("Cancel") { dismiss() }
                }
            }
            .foregroundStyle(Theme.secondaryText)
            .frame(height: 44)
            .padding(.horizontal, 20)

            ProgressView(value: Double(step + 1), total: Double(count))
                .tint(Theme.primary)
                .padding(.horizontal, 24)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    question
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .animation(.easeInOut(duration: 0.2), value: step)

            Button {
                if step < count - 1 { step += 1 } else { finish() }
            } label: {
                Text(step < count - 1 ? "Next" : "Done")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(Theme.onPrimary)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
    }

    @ViewBuilder
    private var question: some View {
        switch step {
        case 0:
            title("How do you plan?", "No wrong answer. Messy is welcome here.")
            ForEach(SetupAnswers.Planning.allCases) { option in
                Choice(label: option.label, detail: option.detail, isOn: answers.planning == option) {
                    answers.planning = option
                }
            }
        case 1:
            title("What's on your plate?", "Pick all that apply. School or work gets its own space, so it stays apart.")
            ForEach(SetupAnswers.Plate.allCases) { option in
                Choice(label: option.label, isOn: answers.plate.contains(option), many: true) {
                    toggle(option, in: \.plate)
                    if answers.plate.isEmpty { answers.plate = [.life] }
                }
            }
        case 2:
            title("What do you want to keep track of?", "Each one becomes a list. Skip it if none, you can always just mention things later.")
            ForEach(SetupAnswers.Starter.allCases) { option in
                Choice(label: option.label, isOn: answers.starters.contains(option), many: true) {
                    toggle(option, in: \.starters)
                }
            }
        default:
            title("Your day?", "So the morning rundown, the evening check-in and the quiet hours land at the right time.")
            ForEach(SetupAnswers.Day.allCases) { option in
                Choice(label: option.label, detail: option.detail, isOn: answers.day == option) {
                    answers.day = option
                }
            }
        }
    }

    private func title(_ text: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(.title.weight(.bold))
                .foregroundStyle(Theme.text)
            Text(subtitle)
                .font(.body)
                .foregroundStyle(Theme.secondaryText)
        }
        .padding(.bottom, 4)
    }

    private func toggle<T: Hashable>(_ option: T, in path: WritableKeyPath<SetupAnswers, Set<T>>) {
        if answers[keyPath: path].contains(option) {
            answers[keyPath: path].remove(option)
        } else {
            answers[keyPath: path].insert(option)
        }
    }

    private func finish() {
        SetupAnswers.apply(answers, store: store)
        Haptics.success()
        if isChanging { dismiss() }
    }
}

/// One answer: a big tappable row.
private struct Choice: View {
    let label: String
    var detail: String?
    let isOn: Bool
    var many = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(label)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    if let detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                Spacer()
                Image(systemName: isOn ? (many ? "checkmark.square.fill" : "checkmark.circle.fill") : (many ? "square" : "circle"))
                    .font(.title3)
                    .foregroundStyle(isOn ? Theme.primary : Theme.secondaryText.opacity(0.5))
            }
            .padding(16)
            .background(Theme.surfaceSecondary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isOn ? Theme.primary : .clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

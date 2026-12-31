import SwiftUI

/// Settings → How you plan & your day. Every setup answer in one place, each with what
/// it changes, saved as soon as it's tapped. Also Ideas (on/off, which kinds) and
/// work or school hours when those are on the plate. See Logic/PlanSummary.swift.
struct HowYouPlanView: View {
    @Environment(ItemStore.self) private var store
    @State private var answers = SetupAnswers.current()
    @State private var editing: Schedule?
    @State private var reruns = false
    @State private var counts = Ideas.counts()
    @AppStorage(Ideas.showKey) private var showMode: Ideas.ShowMode = Ideas.showMode()
    @AppStorage(Areas.enabledKey) private var areasOn = false
    @AppStorage(AreaFilter.storageKey) private var areaFilter = ""
    @AppStorage(ItemStore.asksBeforeMovingKey) private var asksBeforeMovingAgain = true
    @AppStorage(Ideas.offMoodsKey) private var offMoods = ""

    var body: some View {
        Form {
            Section("Your setup") {
                ForEach(PlanSummary.lines(answers, ideas: showMode, schedules: store.schedules.count), id: \.self) { line in
                    Text(line)
                        .font(.subheadline)
                }
            }

            Section {
                ForEach(SetupAnswers.Planning.allCases) { option in
                    Button {
                        withAnimation { answers.planning = option }
                        Haptics.light()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.label)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Theme.text)
                                Text(option.detail)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            if answers.planning == option {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Theme.primary)
                            }
                        }
                    }
                    .accessibilityAddTraits(answers.planning == option ? .isSelected : [])
                }
            } header: {
                Text("How you plan")
            } footer: {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(PlanSummary.changes(answers.planning), id: \.self) { line in
                        Text("· " + line)
                    }
                }
            }

            Section {
                Picker("Your day", selection: $answers.day) {
                    ForEach(SetupAnswers.Day.allCases) { option in
                        Text(option.label.replacingOccurrences(of: " bird", with: "")).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Your day")
            } footer: {
                Text(PlanSummary.dayLine(answers.day))
            }

            Section {
                HStack(spacing: 10) {
                    ForEach(SetupAnswers.Plate.allCases) { option in
                        platePill(option)
                    }
                }
                .padding(.vertical, 4)
                ForEach(hourAreas, id: \.self) { area in
                    let mine = store.schedules.filter { $0.area == area && $0.isCurrent }
                    ForEach(mine) { schedule in
                        Button {
                            editing = schedule
                        } label: {
                            LabeledContent {
                                Text(Schedules.summary(schedule))
                                    .lineLimit(1)
                            } label: {
                                Text((area == .school ? "🎓 " : "💼 ") + schedule.name)
                                    .foregroundStyle(Theme.text)
                            }
                        }
                    }
                    if mine.isEmpty {
                        Button {
                            editing = Schedule(name: area.title, area: area)
                        } label: {
                            LabeledContent {
                                Text("Add")
                                    .foregroundStyle(Theme.primary)
                            } label: {
                                Text(PlanSummary.scheduleLabel(area))
                                    .foregroundStyle(Theme.text)
                            }
                        }
                    }
                }
            } header: {
                Text("What's on your plate")
            } footer: {
                Text("Pick any. School or Work adds tags, a Home filter and your hours on the calendar.")
            }

            Section {
                Picker("✨ What should I do?", selection: $showMode) {
                    ForEach(Ideas.ShowMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                if showMode != .off {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Moods to pick from")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondaryText)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                                  spacing: 8) {
                            ForEach(Ideas.order([:], getAhead: answers.areasOn)) { mood in
                                moodPill(mood)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    if let usual = Ideas.usual(counts) {
                        LabeledContent {
                            Button("Reset") {
                                UserDefaults.standard.removeObject(forKey: Ideas.countsKey)
                                counts = [:]
                                Haptics.light()
                            }
                            .buttonStyle(.borderless)
                        } label: {
                            Text("You usually pick \(usual.label)")
                        }
                    }
                }
            } header: {
                Text("Ideas")
            } footer: {
                Text("Every day: a small ✨ next to the filters, always. Only on free days: the ✨ and a mood card show up when you have 3+ free hours. Off: nothing on Home; it's still in the chat. Ideas only come from your own lists, to-dos, habits and friends, and never move set-time or shared plans.")
            }

            Section {
                Toggle(isOn: $areasOn) {
                    Label("Keep school & work apart", systemImage: "square.split.2x1")
                }
                .onChange(of: areasOn) { _, on in
                    if !on { areaFilter = "" }
                }
                Toggle(isOn: $asksBeforeMovingAgain) {
                    Label("Ask before I move something again", systemImage: "arrow.uturn.right")
                }
            } header: {
                Text("While you plan")
            } footer: {
                Text(brand: "From the third time you move something yourself, wait. asks: move it, drop it, or leave it.")
            }

            Section {
                Button("Answer the setup questions again") { reruns = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("How you plan")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: answers) { _, new in
            var saved = new
            saved.starters = []  // lists come from setup only; never bring back one I deleted
            SetupAnswers.apply(saved, store: store)
        }
        .sheet(item: $editing, onDismiss: {
            answers.plate = SetupAnswers.current().plate  // a new schedule puts work or school on my plate
        }) { schedule in
            ScheduleEditorView(schedule: schedule)
        }
        .fullScreenCover(isPresented: $reruns, onDismiss: {
            answers = SetupAnswers.current()
        }) {
            SetupView(changing: true).environment(store)
        }
    }

    /// School and/or work, when on the plate.
    private var hourAreas: [Item.Area] {
        [.school, .work].filter { answers.plate.contains($0 == .school ? .school : .work) }
    }

    private func platePill(_ option: SetupAnswers.Plate) -> some View {
        let on = answers.plate.contains(option)
        return Button {
            withAnimation {
                if on { answers.plate.remove(option) } else { answers.plate.insert(option) }
                if answers.plate.isEmpty { answers.plate = [.life] }
            }
            Haptics.light()
        } label: {
            Text(option.label)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(on ? Theme.primary : Theme.primarySoft, in: Capsule())
                .foregroundStyle(on ? Theme.onPrimary : Theme.primary)
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func moodPill(_ mood: Ideas.Mood) -> some View {
        var off = Ideas.offMoods(offMoods)
        let on = !off.contains(mood)
        return Button {
            if on { off.insert(mood) } else { off.remove(mood) }
            offMoods = Ideas.raw(off)
            Haptics.light()
        } label: {
            Text(mood.label)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(on ? Theme.primary : Theme.primarySoft, in: Capsule())
                .foregroundStyle(on ? Theme.onPrimary : Theme.primary)
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

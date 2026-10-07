import SwiftUI

/// Pick a race, a date and how often to run; Luna writes the plan.
struct PlanGoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var appModel
    @Environment(TrainingPlanStore.self) private var store
    @Environment(TrainingStore.self) private var training

    @State private var race: RaceDistance
    @State private var raceDate: Date
    @State private var runsPerWeek: Int
    @State private var targetText: String
    @State private var notes: String

    init(initial: TrainingPlan.Goal?) {
        let defaultDate = Calendar.current.date(byAdding: .weekOfYear, value: 10, to: .now)!
        _race = State(initialValue: initial?.race ?? .tenK)
        _raceDate = State(initialValue: initial.map { max($0.raceDate, Self.earliestDate) } ?? defaultDate)
        _runsPerWeek = State(initialValue: initial?.runsPerWeek ?? 3)
        _targetText = State(initialValue: initial?.targetTime.map(Fmt.clock) ?? "")
        _notes = State(initialValue: initial?.notes ?? "")
    }

    private static var earliestDate: Date {
        Calendar.current.date(byAdding: .day, value: 7, to: .now)!
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Race", selection: $race) {
                        ForEach(RaceDistance.allCases) { Text($0.label).tag($0) }
                    }
                    DatePicker("Race day", selection: $raceDate, in: Self.earliestDate..., displayedComponents: .date)
                    Stepper("Runs a week: \(runsPerWeek)", value: $runsPerWeek, in: 2...6)
                } footer: {
                    Text("\(weeks) weeks of training.")
                }
                .listRowBackground(Theme.surface)

                Section {
                    TextField("e.g. 1:05:00", text: $targetText)
                        .keyboardType(.numbersAndPunctuation)
                        .monospacedDigit()
                } header: {
                    Text("Target time (optional)")
                } footer: {
                    if let prediction {
                        Text("Your runs predict \(Fmt.clock(prediction)) today. Leave empty to just finish strong.")
                    } else {
                        Text("Leave empty to just finish strong.")
                    }
                }
                .listRowBackground(Theme.surface)

                Section {
                    TextField("Ankle gets sore after 7 km, can't run Fridays…", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                } header: {
                    Text("Notes for Luna")
                }
                .listRowBackground(Theme.surface)

                Section {
                    Button {
                        Task {
                            if await appModel.buildPlan(goal: goal) { dismiss() }
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if store.isWriting { ProgressView().padding(.trailing, 6) }
                            Text(store.isWriting ? "Luna is writing your plan…" : store.plan == nil ? "Build plan" : "Build new plan")
                            Spacer()
                        }
                    }
                    .disabled(store.isWriting || !isValid)
                } footer: {
                    if let error = store.errorMessage {
                        Text(error).foregroundStyle(Theme.negative)
                    } else if store.plan != nil {
                        Text("This replaces your current plan.")
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Race goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .interactiveDismissDisabled(store.isWriting)
        }
        .presentationBackground(Theme.background)
    }

    private var goal: TrainingPlan.Goal {
        TrainingPlan.Goal(
            race: race,
            targetTime: Self.parseClock(targetText),
            raceDate: Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: raceDate) ?? raceDate,
            runsPerWeek: runsPerWeek,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private var isValid: Bool {
        targetText.trimmingCharacters(in: .whitespaces).isEmpty || Self.parseClock(targetText) != nil
    }

    private var weeks: Int {
        TrainingPlan.weekStarts(from: .now, to: raceDate).count
    }

    private var prediction: TimeInterval? {
        training.runs.predictions?.times.first { $0.race == race }?.time
    }

    /// "25:30" → 1530, "1:05:00" → 3900, "65" → 3900 (minutes).
    static func parseClock(_ text: String) -> TimeInterval? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":").map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        let numbers = parts.map { $0! }
        let seconds: Int
        switch numbers.count {
        case 1: seconds = numbers[0] * 60
        case 2: seconds = numbers[0] * 60 + numbers[1]
        case 3: seconds = numbers[0] * 3600 + numbers[1] * 60 + numbers[2]
        default: return nil
        }
        return seconds > 0 ? TimeInterval(seconds) : nil
    }
}

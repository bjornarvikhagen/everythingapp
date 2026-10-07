import SwiftUI

// Lifting wins, strength goals and next-session targets, shown under Workouts and on
// each exercise.

extension Theme.Tint {
    /// Gold, for lifting wins.
    static let win = Color(red: 0.98, green: 0.8, blue: 0.46)
}

struct LiftWinBadge: View {
    let text: String
    var icon = "trophy.fill"

    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Theme.Tint.win, in: Capsule())
            .lineLimit(1)
            .fixedSize()
    }
}

// MARK: - Wins

/// Streak, all-time tonnage and the latest records and milestones.
struct LiftWinsSection: View {
    @Environment(TrainingStore.self) private var training
    @Environment(EntryStore.self) private var store
    var limit = 6

    var body: some View {
        let recent = LiftWin.headlines(training.wins).prefix(limit)
        let monthAgo = Date.now.addingTimeInterval(-30 * 86_400)
        let lifted = store.workouts.reduce(0) { $0 + $1.workout.totalVolumeKg }

        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Wins")
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 0) {
                    stat("\(training.calendar.liftingWeekStreak())", "week streak")
                    stat("\(LiftWin.headlines(training.wins).filter { $0.date >= monthAgo }.count)", "wins in 30 days")
                    stat(lifted >= 1000 ? "\(((lifted / 100).rounded() / 10).formatted()) t" : Fmt.kg(lifted), "lifted, all time")
                }
                if recent.isEmpty {
                    Text("Beat a weight, rep or volume best and it shows up here.")
                        .font(.footnote)
                        .foregroundStyle(Theme.textTertiary)
                } else {
                    Divider().overlay(Theme.hairline)
                    ForEach(Array(recent)) { win in
                        HStack(spacing: 10) {
                            Image(systemName: win.icon)
                                .foregroundStyle(Theme.Tint.win)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(win.title)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.textPrimary)
                                Text(win.value)
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            Spacer(minLength: 8)
                            Text(Fmt.day(win.date))
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                }
            }
            .card()
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            BigValue(text: value, size: 22)
            Text(label)
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Next session

/// Progressive-overload targets for recently trained exercises.
struct NextSessionSection: View {
    @Environment(TrainingStore.self) private var training
    var limit = 5

    var body: some View {
        let targets = StrengthCoach.nextSessions(training.exercises).prefix(limit)
        if !targets.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(title: "Next session")
                VStack(spacing: 0) {
                    ForEach(Array(targets)) { target in
                        NavigationLink(value: DashboardRoute.exercise(target.exerciseKey)) {
                            NextSessionRow(target: target, last: training.exercise(target.exerciseKey)?.latest, showsName: true)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        if target.id != targets.last?.id {
                            Divider().overlay(Theme.hairline)
                        }
                    }
                }
                .card()
            }
        }
    }
}

struct NextSessionRow: View {
    let target: StrengthCoach.NextSession
    let last: ExerciseHistory.Session?
    var showsName = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(showsName ? target.exercise : target.target)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
                Text(target.reason)
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if showsName {
                    Text(target.target)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                }
                if let last {
                    Text(target.change(from: last))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(target.step == .deload ? Theme.textSecondary : Theme.positive)
                }
            }
        }
        .contentShape(.rect)
    }
}

// MARK: - Goals

/// Strength goals with progress, suggestions worked out from the log, and "Add goal".
struct StrengthGoalsSection: View {
    @Environment(TrainingStore.self) private var training
    @Environment(GoalsStore.self) private var goals
    @State private var editing: GoalSheet.Mode?

    var body: some View {
        let current = goals.goals.strength
        let suggestions = StrengthCoach.suggestions(training.exercises, goals: current)

        if !current.isEmpty || !suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionLabel(title: "Strength goals")
                    Button {
                        editing = .new(nil)
                    } label: {
                        Label("Add", systemImage: "plus")
                            .font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(Theme.glow)
                }

                if !current.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(current) { goal in
                            Button {
                                editing = .edit(goal)
                            } label: {
                                StrengthGoalRow(goal: goal, history: training.exercise(goal.exerciseKey))
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) {
                                    withAnimation { goals.removeStrengthGoal(goal) }
                                } label: {
                                    Label("Delete goal", systemImage: "trash")
                                }
                            }
                            if goal.id != current.last?.id {
                                Divider().overlay(Theme.hairline)
                            }
                        }
                    }
                    .card()
                }

                if !suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Suggested from your log")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.bottom, 4)
                        ForEach(suggestions) { suggestion in
                            SuggestionRow(suggestion: suggestion) {
                                withAnimation {
                                    goals.setStrengthGoal(StrengthCoach.goal(from: suggestion, history: training.exercise(suggestion.exerciseKey)))
                                }
                            }
                            .padding(.vertical, 8)
                        }
                    }
                    .card()
                }
            }
            .sheet(item: $editing) { mode in
                GoalSheet(mode: mode)
            }
        }
    }
}

struct StrengthGoalRow: View {
    let goal: StrengthGoal
    let history: ExerciseHistory?

    var body: some View {
        let progress = StrengthCoach.progress(of: goal, history: history)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(goal.exercise)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 8)
                Text(goal.target)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
            }
            ProgressBar(progress: progress.fraction, tint: progress.achievedAt != nil ? Theme.Tint.win : Theme.Tint.workouts)
            HStack(spacing: 6) {
                if let achieved = progress.achievedAt {
                    LiftWinBadge(text: "Achieved", icon: "checkmark.seal.fill")
                    Text(Fmt.day(achieved)).foregroundStyle(Theme.textSecondary)
                } else {
                    if let onTrack = progress.onTrack {
                        Text(onTrack ? "On track" : "Behind")
                            .fontWeight(.semibold)
                            .foregroundStyle(onTrack ? Theme.positive : Theme.negative)
                    }
                    Text(status(progress))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .font(.caption)
            .monospacedDigit()
        }
        .contentShape(.rect)
    }

    /// "Best 80 kg × 5 · 60 % · by 2 Dec"
    private func status(_ progress: StrengthCoach.Progress) -> String {
        var parts: [String] = []
        if let best = progress.best { parts.append("Best \(best)") }
        parts.append("\(Int(progress.fraction * 100)) %")
        if let deadline = goal.deadline {
            parts.append("by \(deadline.formatted(.dateTime.day().month(.abbreviated)))")
        }
        return parts.joined(separator: " · ")
    }
}

private struct SuggestionRow: View {
    let suggestion: StrengthCoach.Suggestion
    let add: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(suggestion.exercise): \(suggestion.target)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                Text("By \(suggestion.deadline.formatted(.dateTime.day().month(.abbreviated))). \(suggestion.reason)")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer(minLength: 8)
            Button(action: add) {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.glow)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Add goal")
        }
    }
}

/// On one exercise's progress screen: its goal (or a suggested one) and next target.
struct ExerciseCoachCard: View {
    @Environment(GoalsStore.self) private var goals
    let history: ExerciseHistory
    @State private var editing: GoalSheet.Mode?

    var body: some View {
        let goal = goals.goals.strength.first { $0.exerciseKey == history.key }
        VStack(alignment: .leading, spacing: 14) {
            if let next = StrengthCoach.nextSession(for: history) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("NEXT SESSION")
                        .font(.caption2.weight(.semibold))
                        .tracking(1.2)
                        .foregroundStyle(Theme.textTertiary)
                    NextSessionRow(target: next, last: history.latest)
                }
            }
            Divider().overlay(Theme.hairline)
            VStack(alignment: .leading, spacing: 6) {
                Text("GOAL")
                    .font(.caption2.weight(.semibold))
                    .tracking(1.2)
                    .foregroundStyle(Theme.textTertiary)
                if let goal {
                    Button {
                        editing = .edit(goal)
                    } label: {
                        StrengthGoalRow(goal: goal, history: history)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        editing = .new(history.key)
                    } label: {
                        HStack {
                            Text(StrengthCoach.suggestGoal(for: history).map { "Set a goal: try \($0.target)" } ?? "Set a goal")
                                .font(.subheadline)
                                .monospacedDigit()
                            Spacer()
                            Image(systemName: "plus.circle.fill")
                        }
                        .foregroundStyle(Theme.glow)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card()
        .sheet(item: $editing) { mode in
            GoalSheet(mode: mode)
        }
    }
}

// MARK: - Goal sheet

/// New or edit: pick an exercise, start from the suggested target, adjust, save.
struct GoalSheet: View {
    enum Mode: Identifiable {
        /// Optionally for a given exercise key.
        case new(String?)
        case edit(StrengthGoal)

        var id: String {
            switch self {
            case .new(let key): "new-\(key ?? "")"
            case .edit(let goal): goal.id.uuidString
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(TrainingStore.self) private var training
    @Environment(GoalsStore.self) private var goals
    let mode: Mode

    @State private var exerciseKey = ""
    @State private var targetKg = 0.0
    @State private var targetReps = 5
    @State private var hasDeadline = true
    @State private var deadline = Date.now.addingTimeInterval(56 * 86_400)
    @State private var loaded = false

    private var history: ExerciseHistory? { training.exercise(exerciseKey) }
    private var isBodyweight: Bool { history?.isBodyweight ?? false }
    private var suggestion: StrengthCoach.Suggestion? { history.flatMap { StrengthCoach.suggestGoal(for: $0) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Exercise", selection: $exerciseKey) {
                        ForEach(training.exercises) { Text($0.name).tag($0.key) }
                    }
                    .onChange(of: exerciseKey) { applySuggestion() }
                    if let best = history?.best {
                        LabeledContent("Best so far", value: best.weightKg.map { "\(Fmt.kg($0)) × \(best.reps)" } ?? "\(best.reps) reps")
                    }
                }
                .listRowBackground(Theme.surface)

                Section {
                    if !isBodyweight {
                        Stepper(value: $targetKg, in: 1...500, step: increment) {
                            LabeledContent("Weight", value: Fmt.kg(targetKg))
                        }
                    }
                    Stepper(value: $targetReps, in: 1...100) {
                        LabeledContent("Reps", value: "\(targetReps)")
                    }
                    Toggle("Deadline", isOn: $hasDeadline)
                    if hasDeadline {
                        DatePicker("By", selection: $deadline, in: Date.now..., displayedComponents: .date)
                    }
                } header: {
                    Text("Target")
                } footer: {
                    if let suggestion, case .new = mode {
                        Text("Suggested \(suggestion.target). \(suggestion.reason)")
                    } else if !isBodyweight {
                        Text("Est. 1RM \(Fmt.kg(StrengthCoach.estimatedMax(targetKg, reps: targetReps).rounded()))")
                    }
                }
                .listRowBackground(Theme.surface)

                if case .edit(let goal) = mode {
                    Section {
                        Button("Delete goal", role: .destructive) {
                            goals.removeStrengthGoal(goal)
                            dismiss()
                        }
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(isEditing ? "Edit goal" : "New goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(history == nil)
                }
            }
            .onAppear(perform: load)
        }
        .presentationBackground(Theme.background)
    }

    private var isEditing: Bool {
        if case .edit = mode { true } else { false }
    }

    private var increment: Double {
        StrengthCoach.increment(for: exerciseKey, at: targetKg)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        switch mode {
        case .new(let key):
            exerciseKey = key ?? StrengthCoach.suggestions(training.exercises, goals: goals.goals.strength, limit: 1).first?.exerciseKey
                ?? training.exercises.first?.key ?? ""
            applySuggestion()
        case .edit(let goal):
            exerciseKey = goal.exerciseKey
            targetKg = goal.targetKg ?? 0
            targetReps = goal.targetReps
            hasDeadline = goal.deadline != nil
            deadline = goal.deadline ?? deadline
        }
    }

    /// New goals start from the suggestion for the picked exercise.
    private func applySuggestion() {
        guard case .new = mode, let suggestion else { return }
        targetKg = suggestion.targetKg ?? 0
        targetReps = suggestion.targetReps
        deadline = suggestion.deadline
    }

    private func save() {
        guard let history else { return }
        var goal: StrengthGoal
        if case .edit(let existing) = mode, existing.exerciseKey == exerciseKey {
            goal = existing
        } else {
            goal = StrengthGoal(exerciseKey: history.key, exercise: history.name, targetReps: targetReps,
                                baseline: StrengthCoach.score(history, bodyweight: isBodyweight))
        }
        goal.targetKg = isBodyweight ? nil : targetKg
        goal.targetReps = targetReps
        goal.deadline = hasDeadline ? deadline : nil
        if case .edit(let existing) = mode, existing.exerciseKey != exerciseKey {
            goals.removeStrengthGoal(existing)
        }
        goals.setStrengthGoal(goal)
        dismiss()
    }
}

#Preview {
    ScrollView {
        VStack(spacing: 20) {
            StrengthGoalsSection()
            NextSessionSection()
            LiftWinsSection()
        }
        .padding()
    }
    .background(AppBackground())
    .previewEnvironment()
}

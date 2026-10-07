import SwiftUI

enum WorkoutsModule {
    static let module = DashboardModule(
        id: "workouts",
        title: "Training",
        subtitle: "Sessions this week and your last workout",
        icon: "figure.strengthtraining.traditional",
        tint: Theme.Tint.workouts,
        size: .wide,
        section: .training,
        briefing: TrainingBriefing.module,
        card: { WorkoutsCard() },
        detail: { WorkoutsDetail() }
    )
}

/// One row: sessions this week, and the last workout.
struct WorkoutsCard: View {
    @Environment(EntryStore.self) private var store
    @Environment(ProfileStore.self) private var profile

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            BigValue(text: "\(store.workoutCount())", size: 22)
            Text("this week")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 12)
            if let last = store.workouts.first {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(last.workout.title ?? "Last session")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(([Fmt.day(last.entry.date)] + kcal(last.workout)).joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .lineLimit(1)
            } else {
                Text("No workouts yet").font(.footnote).foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

extension WorkoutsCard {
    fileprivate func kcal(_ workout: Workout) -> [String] {
        guard let estimator = profile.estimator(using: store) else { return [] }
        return ["≈ \(Fmt.number(Int(estimator.estimate(workout).kcal))) kcal"]
    }
}

struct WorkoutsDetail: View {
    @Environment(EntryStore.self) private var store
    @Environment(TrainingStore.self) private var training

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if store.workouts.isEmpty {
                IntegrationPlaceholder(
                    icon: "figure.run",
                    title: "No workouts yet",
                    message: "Tap \"Log anything\" on the dashboard and describe your session.",
                    tint: Theme.Tint.workouts
                )
            }
            let exercises = training.exercises
            if !exercises.isEmpty {
                SectionLabel(title: "Exercises")
                VStack(spacing: 0) {
                    ForEach(exercises) { history in
                        NavigationLink(value: DashboardRoute.exercise(history.key)) {
                            ExerciseRow(history: history)
                        }
                        .buttonStyle(.plain)
                        if history.id != exercises.last?.id {
                            Divider().overlay(Theme.hairline)
                        }
                    }
                }
                .card()
                SectionLabel(title: "Sessions")
            }

            ForEach(store.workouts, id: \.entry.id) { item in
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(title: "\(Fmt.day(item.entry.date)) · \(Fmt.time(item.entry.date))")
                    WorkoutSummaryView(workout: item.workout)
                        .card()
                        .editable(item.entry)
                }
            }
        }
    }
}

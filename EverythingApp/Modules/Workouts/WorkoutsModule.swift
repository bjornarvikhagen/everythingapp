import SwiftUI

enum WorkoutsModule {
    static let module = DashboardModule(
        id: "workouts",
        title: "Workouts",
        subtitle: "Gym sessions, lifting wins, strength goals and next-session targets",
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
    @Environment(TrainingStore.self) private var training

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            BigValue(text: "\(store.nonRunWorkoutCount())", size: 22)
            Text("this week")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            let wins = winsThisWeek
            if wins > 0 {
                LiftWinBadge(text: wins == 1 ? "1 win" : "\(wins) wins")
            }
            Spacer(minLength: 12)
            if let last = store.nonRunWorkouts.first {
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
    fileprivate var winsThisWeek: Int {
        let week = TrainingCalendar.week()
        return LiftWin.headlines(training.wins).filter { week.contains($0.date) }.count
    }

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
            if store.nonRunWorkouts.isEmpty {
                IntegrationPlaceholder(
                    icon: "figure.strengthtraining.traditional",
                    title: "No workouts yet",
                    message: "Log a gym session, ride or swim and it shows up here. Runs live under Running.",
                    tint: Theme.Tint.workouts
                )
            }
            StrengthGoalsSection()
            NextSessionSection()
            if !training.exercises.isEmpty {
                LiftWinsSection()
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

            ForEach(store.nonRunWorkouts, id: \.entry.id) { item in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        SectionLabel(title: "\(Fmt.day(item.entry.date)) · \(Fmt.time(item.entry.date))")
                        ForEach(LiftWin.headlines(training.wins.filter { $0.entryID == item.entry.id }).prefix(2)) {
                            LiftWinBadge(text: $0.badge, icon: $0.icon)
                        }
                    }
                    WorkoutSummaryView(workout: item.workout)
                        .card()
                        .editable(item.entry)
                }
            }
        }
    }
}

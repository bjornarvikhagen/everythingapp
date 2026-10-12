import SwiftUI

// "Show the working": how an energy number was made, line by line, from the same parts
// the estimator adds up, so what's shown can't drift from what's counted.

/// One step of the working: what it is, how it was worked out, and its kcal.
private struct WorkingLine: View {
    let label: String
    var detail: String?
    var kcal: Double?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).foregroundStyle(Theme.textPrimary)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if let kcal {
                Text(Self.kcal(kcal))
                    .foregroundStyle(kcal < 0 ? Theme.textSecondary : Theme.textPrimary)
            }
        }
        .font(.subheadline)
        .monospacedDigit()
        .padding(.vertical, 6)
    }

    /// Truncated like every other kcal in the app, so the same number reads the same here.
    static func kcal(_ value: Double) -> String {
        "\(value < 0 ? "−" : "")\(Fmt.number(Int(abs(value)))) kcal"
    }
}

/// A titled group of lines with its subtotal.
private struct WorkingSection<Lines: View>: View {
    let title: String
    let kcal: Double
    @ViewBuilder let lines: Lines

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                Text(WorkingLine.kcal(kcal)).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            .foregroundStyle(Theme.textPrimary)
            .padding(.bottom, 4)
            lines
        }
        .card()
    }
}

private func minutes(_ value: Double) -> String {
    Fmt.duration((value * 60).rounded())
}

private func oneDecimal(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...1)))
}

// MARK: - Workouts

/// How a workout's active kcal was estimated: each exercise and cardio session, less
/// what resting would have burned over the same time.
struct WorkoutEnergyWorking: View {
    let workout: Workout
    let estimator: EnergyEstimator

    var body: some View {
        let estimate = estimator.estimate(workout)
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .lastTextBaseline) {
                BigValue(text: "≈ \(Fmt.number(Int(estimate.kcal))) kcal", size: 26)
                Text("active, on top of resting")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }

            WorkingSection(title: "During the session", kcal: estimate.parts.reduce(0) { $0 + $1.kcal }) {
                ForEach(estimate.parts) { part in
                    WorkingLine(label: part.name, detail: detail(part), kcal: part.kcal)
                }
            }

            WorkingSection(title: "Resting you'd burn anyway", kcal: -estimate.restingKcal) {
                WorkingLine(
                    label: "\(minutes(estimate.minutes)) × \(oneDecimal(estimator.bmr / 1440)) kcal a minute",
                    detail: "Your resting rate. The day's resting energy already counts these minutes."
                )
            }

            Text("""
            kcal = METs × \(Fmt.kg(estimator.weightKg)) × hours, with METs from the Compendium of Physical \
            Activities. Strength sets are timed at ~\(Int(EnergyEstimator.secondsPerRep)) s per rep plus \
            ~\(Int(EnergyEstimator.restPerSetSeconds)) s rest per set, at \(Int(EnergyEstimator.strengthMET)) METs. \
            Cardio METs follow the pace. An estimate, not a measurement.
            """)
            .font(.footnote)
            .foregroundStyle(Theme.textTertiary)
        }
    }

    private func detail(_ part: EnergyEstimator.WorkoutEstimate.Part) -> String {
        var text = "\(minutes(part.minutes)) at \(oneDecimal(part.met)) METs"
        if let kmh = part.kmh {
            text += " (\(oneDecimal(kmh)) km/h)"
            if part.assumedTime { text += ". No time logged, so a typical pace is assumed" }
        }
        return text
    }
}

/// The working for a workout's kcal, as a sheet.
struct WorkoutEnergySheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let workout: Workout
    let estimator: EnergyEstimator

    var body: some View {
        NavigationStack {
            ScrollView {
                WorkoutEnergyWorking(workout: workout, estimator: estimator)
                    .padding(Theme.gutter)
            }
            .background(AppBackground())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.background)
    }
}

// MARK: - Days

/// How a day's burned kcal adds up: resting, steps and training, or the Apple Watch's
/// readings on days it measured.
struct DayEnergyWorking: View {
    let day: EnergyEstimator.DayEnergy
    let estimator: EnergyEstimator

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "How \(Fmt.number(Int(day.burned))) kcal adds up")
            if day.isMeasured {
                measured
            } else {
                resting
                steps
                training
            }
        }
    }

    @ViewBuilder private var measured: some View {
        WorkingSection(title: "Resting", kcal: day.resting) {
            WorkingLine(label: "Apple Watch resting energy")
        }
        WorkingSection(title: "Active", kcal: day.active) {
            WorkingLine(
                label: "Apple Watch active energy",
                detail: "Measured, so it replaces the steps and training estimates."
            )
            ForEach(day.workouts) { workout in
                WorkingLine(label: workout.title, detail: "Logged ≈ \(WorkingLine.kcal(workout.kcal)); not added again, the Watch measured it")
            }
        }
    }

    private var resting: some View {
        WorkingSection(title: "Resting", kcal: day.resting) {
            WorkingLine(
                label: "\(Fmt.number(Int(estimator.bmr))) kcal a day",
                detail: "Mifflin–St Jeor for \(person), \(Int(estimator.heightCm)) cm, \(Fmt.kg(estimator.weightKg))"
            )
            if day.dayFraction < 1 {
                WorkingLine(label: "So far today", detail: "\(Int((day.dayFraction * 100).rounded())) % of the day has passed")
            }
        }
    }

    private var person: String {
        switch estimator.sex {
        case .male: "a \(estimator.age)-year-old man"
        case .female: "a \(estimator.age)-year-old woman"
        case .unspecified: "a \(estimator.age)-year-old (midway between the male and female formulas)"
        }
    }

    private var steps: some View {
        WorkingSection(title: "Steps", kcal: day.steps) {
            if let count = day.stepCount {
                let km = Double(count) * estimator.strideMeters / 1000
                WorkingLine(
                    label: "\(Fmt.number(count)) steps",
                    detail: "From Apple Health, × \(estimator.strideMeters.formatted(.number.precision(.fractionLength(2)))) m stride = \(Fmt.km(km))"
                )
                ForEach(day.overlaps, id: \.self) { overlap in
                    WorkingLine(label: "− \(Fmt.km(overlap.countedKm)) for \(overlap.title)", detail: overlapDetail(overlap))
                }
                WorkingLine(
                    label: "\(Fmt.km(day.walkedKm)) walked",
                    detail: "× \(oneDecimal(EnergyEstimator.walkingKcalPerKgKm)) kcal per kg per km × \(Fmt.kg(estimator.weightKg)), on top of resting"
                )
            } else {
                WorkingLine(label: "No steps", detail: "Apple Health has no steps for this day, or isn't connected.")
            }
        }
    }

    private func overlapDetail(_ overlap: EnergyEstimator.DayEnergy.Overlap) -> String {
        let when = "\(Fmt.time(overlap.window.start))–\(Fmt.time(overlap.window.end))"
        guard let seen = overlap.stepsSeen else {
            return "\(Fmt.km(overlap.km)) logged. No step detail for then, so it's assumed the phone counted all of it."
        }
        let carried = overlap.countedKm >= overlap.km * 0.5
        return "\(Fmt.km(overlap.km)) logged; your phone counted \(Fmt.number(seen)) steps \(when). "
            + (carried ? "It was on you, so those steps are the run and aren't counted twice."
                       : "It wasn't on you, so the run counts in full under Training.")
    }

    private var training: some View {
        WorkingSection(title: "Training", kcal: day.training) {
            if day.workouts.isEmpty {
                WorkingLine(label: "No workouts logged")
            }
            ForEach(day.workouts) { workout in
                WorkingLine(label: workout.title, detail: "Active kcal, as on the workout", kcal: workout.kcal)
            }
        }
    }
}

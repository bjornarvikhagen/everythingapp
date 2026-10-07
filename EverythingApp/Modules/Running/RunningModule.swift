import Charts
import SwiftUI

enum RunningModule {
    static let module = DashboardModule(
        id: "running",
        title: "Running",
        subtitle: "Weekly distance, records and race predictions",
        icon: "figure.run",
        tint: Theme.Tint.running,
        size: .wide,
        section: .training,
        briefing: RunningBriefing.module,
        card: { RunningCard() },
        detail: { RunningDetail() }
    )
}

struct RunningCard: View {
    @Environment(TrainingStore.self) private var training
    @Environment(HealthStore.self) private var health
    @Environment(GoalsStore.self) private var goals

    var body: some View {
        let history = training.runs
        let thisWeek = history.distance(in: TrainingCalendar.week(offset: 0))
        let lastWeek = history.distance(in: TrainingCalendar.week(offset: -1))

        if let last = history.runs.first {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        BigValue(text: Fmt.km(thisWeek))
                        Text("this week").font(.footnote).foregroundStyle(Theme.textSecondary)
                    }
                    Text(weekLine(thisWeek: thisWeek, lastWeek: lastWeek))
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                    let load = training.load()
                    if load.needsAttention {
                        LoadWarningLine(load: load)
                    }
                    HStack(spacing: 6) {
                        Text("\(Fmt.day(last.date)) · \(Fmt.km(last.distanceKm))\(last.pace.map { " · \(Fmt.pace($0))" } ?? "")")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        if let record = last.records.first {
                            RecordBadge(record: record)
                        }
                    }
                }
                Spacer(minLength: 0)
                WeeklyBars(weeks: history.weeklyDistance(weeks: 8), height: 52)
                    .frame(width: 80)
            }
        } else {
            EmptyModuleText(text: health.status == .connected
                ? "No runs yet. Log one, or record it on your watch."
                : "Log a run, or connect Apple Health to bring in your watch runs.")
        }
    }
}

extension RunningCard {
    /// "40 % of 20 km goal · last week 12 km", or just last week without a goal.
    fileprivate func weekLine(thisWeek: Double, lastWeek: Double) -> String {
        let goal = goals.goals.weeklyRunKm
        let last = "last week \(Fmt.km(lastWeek))"
        guard goal > 0 else { return "Last week \(Fmt.km(lastWeek))" }
        return "\(Int(thisWeek / Double(goal) * 100)) % of \(goal) km goal · \(last)"
    }
}

struct RecordBadge: View {
    let record: RunRecord

    var body: some View {
        Text(record.badge)
            .font(.caption2.weight(.bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Theme.Tint.running, in: Capsule())
            .fixedSize()
    }
}

private struct WeeklyBars: View {
    let weeks: [(weekStart: Date, km: Double)]
    var height: CGFloat = 160
    var showAxis = false

    var body: some View {
        Chart(weeks, id: \.weekStart) { week in
            BarMark(x: .value("Week", week.weekStart, unit: .weekOfYear), y: .value("km", week.km))
                .cornerRadius(4)
                .foregroundStyle(week.weekStart == weeks.last?.weekStart ? Theme.Tint.running : Theme.Tint.running.opacity(0.35))
        }
        .chartXAxis(showAxis ? .automatic : .hidden)
        .chartYAxis(showAxis ? .automatic : .hidden)
        .chartXAxis {
            if showAxis {
                AxisMarks(values: .stride(by: .weekOfYear, count: 2)) {
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated)).foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .chartYAxis {
            if showAxis {
                AxisMarks(position: .leading) {
                    AxisGridLine().foregroundStyle(.white.opacity(0.06))
                    AxisValueLabel().foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .frame(height: height)
    }
}

struct RunningDetail: View {
    @Environment(TrainingStore.self) private var training
    @Environment(HealthStore.self) private var health

    var body: some View {
        let history = training.runs
        let thisWeek = history.distance(in: TrainingCalendar.week(offset: 0))
        let lastWeek = history.distance(in: TrainingCalendar.week(offset: -1))

        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                BigValue(text: Fmt.km(thisWeek), size: 40)
                DeltaLabel(value: thisWeek - lastWeek, text: "\(Fmt.km(abs(thisWeek - lastWeek))) vs last week")
            }

            WeeklyBars(weeks: history.weeklyDistance(weeks: 12), showAxis: true)
                .card()

            if !history.runs.isEmpty {
                SectionLabel(title: "Training load")
                TrainingLoadCard(load: training.load())
            }

            if !training.calendar.days.isEmpty {
                SectionLabel(title: "Consistency")
                ConsistencySection()
            }

            if !history.records.isEmpty {
                SectionLabel(title: "Personal records")
                VStack(spacing: 0) {
                    ForEach(history.records) { record in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.kind.label).foregroundStyle(Theme.textPrimary)
                                Text(Fmt.day(record.run.date)).font(.caption).foregroundStyle(Theme.textTertiary)
                            }
                            Spacer()
                            Text(recordValue(record))
                                .font(.body.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.textPrimary)
                        }
                        .padding(.vertical, 10)
                    }
                }
                .card()
            }

            if let predictions = history.predictions {
                SectionLabel(title: "Race predictions")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(predictions.times) { prediction in
                        HStack {
                            Text(prediction.race.label).foregroundStyle(Theme.textSecondary)
                            Spacer()
                            Text(Fmt.clock(prediction.time)).monospacedDigit().foregroundStyle(Theme.textPrimary)
                        }
                        .padding(.vertical, 8)
                    }
                    Text("From your \(Fmt.km(predictions.basis.distanceKm)) on \(Fmt.day(predictions.basis.date)) (Riegel formula).")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 6)
                }
                .card()
            }

            let recent = history.runs.filter { $0.date >= Date.now.addingTimeInterval(-120 * 86_400) && $0.pace != nil }
            if recent.count > 2 {
                SectionLabel(title: "Pace, last 4 months")
                Chart(recent) { run in
                    PointMark(x: .value("Date", run.date), y: .value("Pace", run.pace! / 60))
                        .foregroundStyle(run.records.isEmpty ? Theme.Tint.running.opacity(0.5) : Theme.Tint.running)
                        .symbolSize(run.records.isEmpty ? 25 : 50)
                }
                // Faster is better, so pace runs top-down.
                .chartYScale(domain: .automatic(includesZero: false, reversed: true))
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine().foregroundStyle(.white.opacity(0.06))
                        AxisValueLabel {
                            if let minutes = value.as(Double.self) { Text(Fmt.clock(minutes * 60)) }
                        }
                        .foregroundStyle(Theme.textTertiary)
                    }
                }
                .chartXAxis {
                    AxisMarks { AxisValueLabel(format: .dateTime.day().month(.abbreviated)).foregroundStyle(Theme.textTertiary) }
                }
                .frame(height: 180)
                .card()
            }

            if !history.runs.isEmpty {
                SectionLabel(title: "Runs")
                VStack(spacing: 0) {
                    ForEach(history.runs) { run in
                        RunRow(run: run)
                    }
                }
                .card()
            }

            if history.runs.isEmpty {
                IntegrationPlaceholder(
                    icon: "figure.run",
                    title: "No runs yet",
                    message: "Log a run (\"easy 8k in 44 min, avg HR 145\") or connect Apple Health to import watch runs.",
                    tint: Theme.Tint.running
                )
            }

            Text("Training load compares the last 7 days with your average week over the last 4. Log how a run felt (\"hard, ankle sore after\") and Luna watches for pain patterns.")
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)

            Text("Records use each run's totals: a 5K record comes from runs of about 5 km (4.9 to 5.5 km), timed at exactly 5 km.")
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private func recordValue(_ record: RunHistory.Record) -> String {
        switch record.kind {
        case .longest: Fmt.km(record.run.distanceKm)
        case .fastestPace: record.run.pace.map(Fmt.pace) ?? "–"
        case .distance: record.time.map(Fmt.clock) ?? "–"
        }
    }
}

private struct RunRow: View {
    let run: Run

    var body: some View {
        let row = VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Fmt.day(run.date)).foregroundStyle(Theme.textSecondary)
                ForEach(run.records) { RecordBadge(record: $0) }
                Spacer()
                Text("\(Fmt.km(run.distanceKm))\(run.duration.map { " · \(Fmt.clock($0))" } ?? "")")
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
            }
            .font(.subheadline)
            Text(details)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.vertical, 10)

        if let entry = run.loggedEntry {
            row.editable(entry)
        } else {
            row
        }
    }

    private var details: String {
        var parts: [String] = []
        if let type = run.runType { parts.append(type.label) }
        if let pace = run.pace { parts.append(Fmt.pace(pace)) }
        if let hr = run.avgHeartRate { parts.append("avg \(hr) bpm") }
        if let up = run.elevationGainM, up >= 1 { parts.append("↑ \(Int(up)) m") }
        if let feel = Fmt.feel(effort: run.effort, painLevel: run.painLevel, painArea: run.painArea) { parts.append(feel) }
        switch run.source {
        case .health(let app): parts.append(app)
        case .logged: parts.append("Logged")
        }
        return parts.joined(separator: " · ")
    }
}

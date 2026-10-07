import SwiftUI

enum PlanModule {
    static let module = DashboardModule(
        id: "plan",
        title: "Plan",
        subtitle: "Luna's running plan towards a race",
        icon: "flag.checkered",
        tint: Theme.Tint.running,
        size: .wide,
        section: .training,
        briefing: PlanBriefing.module,
        card: { PlanCard() },
        detail: { PlanDetail() }
    )
}

extension TrainingPlan.Status {
    var icon: String {
        switch self {
        case .done: "checkmark.circle.fill"
        case .missed: "xmark.circle"
        case .today: "circle.dotted"
        case .upcoming: "circle"
        }
    }

    var tint: Color {
        switch self {
        case .done: Theme.positive
        case .missed: Theme.negative.opacity(0.8)
        case .today: Theme.Tint.running
        case .upcoming: Theme.textTertiary
        }
    }
}

/// "In 7 weeks", "In 4 days", "Tomorrow", "Today".
private func countdown(_ days: Int) -> String {
    switch days {
    case ..<0: "Done"
    case 0: "Race day"
    case 1: "Tomorrow"
    case 2..<14: "In \(days) days"
    default: "In \(days / 7) weeks"
    }
}

struct PlanCard: View {
    @Environment(TrainingPlanStore.self) private var store
    @Environment(TrainingStore.self) private var training

    var body: some View {
        if let plan = store.plan, !plan.isFinished {
            let statuses = plan.statuses(runs: training.runs.runs)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    if let next = plan.nextSession(runs: training.runs.runs) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(nextLabel(next, status: statuses[next.id]))
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                            Text(next.title)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(Theme.textPrimary)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(plan.goal.label)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.textSecondary)
                        Text(countdown(plan.daysToRace()))
                            .font(.caption)
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                if let week = plan.week(containing: .now), !week.sessions.isEmpty {
                    WeekStrip(week: week, statuses: statuses)
                }
            }
        } else if let plan = store.plan {
            EmptyModuleText(text: "\(plan.goal.race.label) on \(Fmt.day(plan.goal.raceDate)) is behind you. Set a new goal.")
        } else {
            EmptyModuleText(text: store.isEnabled
                ? "Set a race goal and Luna builds your plan around how you run now."
                : "Needs an OpenAI key (see Settings).")
        }
    }

    /// "Today", "Next" (its day has passed but the week hasn't), or the day.
    private func nextLabel(_ session: TrainingPlan.Session, status: TrainingPlan.Status?) -> String {
        if Calendar.current.isDateInToday(session.date) { return "Today" }
        return session.date < Calendar.current.startOfDay(for: .now) ? "Next · any day this week" : Fmt.day(session.date)
    }
}

/// The week's sessions as small labelled dots: done, missed, today, upcoming.
private struct WeekStrip: View {
    let week: TrainingPlan.Week
    let statuses: [TrainingPlan.Session.ID: TrainingPlan.Status]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(week.sessions) { session in
                let status = statuses[session.id] ?? .upcoming
                HStack(spacing: 4) {
                    Image(systemName: status.icon)
                        .foregroundStyle(status.tint)
                    Text(session.date.formatted(.dateTime.weekday(.abbreviated)))
                        .foregroundStyle(Theme.textSecondary)
                }
                .font(.caption2)
            }
            Spacer(minLength: 0)
            Text("\(Fmt.km(week.plannedKm)) planned")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
        }
    }
}

struct PlanDetail: View {
    @Environment(TrainingPlanStore.self) private var store
    @Environment(TrainingStore.self) private var training
    @Environment(AppModel.self) private var appModel
    @State private var isSettingGoal = false
    @State private var isConfirmingDelete = false
    @State private var adjustRequest = ""
    @State private var showEarlierWeeks = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let plan = store.plan {
                header(plan)
                adjustCard(plan)
                weeks(plan)

                HStack(spacing: 10) {
                    Button("New goal") { isSettingGoal = true }
                        .buttonStyle(SecondaryButtonStyle())
                    Button("Delete plan", role: .destructive) { isConfirmingDelete = true }
                        .buttonStyle(SecondaryButtonStyle())
                }
            } else {
                IntegrationPlaceholder(
                    icon: "flag.checkered",
                    title: "No plan yet",
                    message: "Pick a race and a date. Luna looks at your recent runs, load and any pain you've logged, and builds the weeks in between.",
                    tint: Theme.Tint.running
                )
                Button("Set a race goal") { isSettingGoal = true }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!store.isEnabled)
            }

            Text("Plans follow the usual rules: about 10 % more distance a week at most, a cutback week every 3–4 weeks, mostly easy running, and a taper before race day. Runs tick sessions off in order, whatever the day; a session only counts as missed once its week is over. Run well past a session and Luna reworks the plan around it.")
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
        }
        .sheet(isPresented: $isSettingGoal) {
            PlanGoalSheet(initial: store.plan?.goal)
        }
        .confirmationDialog("Delete this plan?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete plan", role: .destructive) { withAnimation { store.delete() } }
        }
    }

    @ViewBuilder
    private func header(_ plan: TrainingPlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                BigValue(text: plan.goal.label, size: 28)
                Spacer()
                Text(countdown(plan.daysToRace()))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            Text(Fmt.day(plan.goal.raceDate) + " · " + plan.goal.raceDate.formatted(.dateTime.year()))
                .font(.caption)
                .foregroundStyle(Theme.textTertiary)
            Label("Luna", systemImage: "sparkle")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.glow)
                .padding(.top, 4)
            Text(Fmt.keepingNumbersTogether(plan.summary))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            if let note = plan.revisionNote, let revised = plan.revisedAt {
                Text("Adjusted \(Fmt.day(revised).lowercased()): \(note)")
                    .font(.footnote)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func adjustCard(_ plan: TrainingPlan) -> some View {
        let missed = plan.missedSinceRevision(runs: training.runs.runs)
        let load = training.load()
        VStack(alignment: .leading, spacing: 12) {
            if missed > 0 || !load.recentPain.isEmpty || load.status.isWarning {
                Label(reason(missed: missed, load: load), systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Theme.Tint.energy)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField("Anything to change? (optional)", text: $adjustRequest, axis: .vertical)
                .font(.subheadline)
                .lineLimit(1...3)
            Button {
                Task {
                    if await appModel.adjustPlan(request: adjustRequest) { adjustRequest = "" }
                }
            } label: {
                Label(store.isWriting ? "Luna is adjusting…" : "Adjust with Luna", systemImage: "sparkles")
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(store.isWriting || !store.isEnabled || plan.isFinished)
            if let error = store.errorMessage {
                Text(error).font(.caption).foregroundStyle(Theme.negative)
            }
        }
        .card()
    }

    private func reason(missed: Int, load: TrainingLoad) -> String {
        var parts: [String] = []
        if missed > 0 { parts.append("\(missed) missed session\(missed == 1 ? "" : "s")") }
        if let pain = load.recentPain.first { parts.append(pain.label) }
        if load.status.isWarning { parts.append(load.status.label.lowercased()) }
        let text = parts.joined(separator: " · ")
        return text.prefix(1).uppercased() + text.dropFirst() + ". Worth adjusting the plan."
    }

    @ViewBuilder
    private func weeks(_ plan: TrainingPlan) -> some View {
        let statuses = plan.statuses(runs: training.runs.runs)
        let thisWeek = TrainingCalendar.weekStart()
        let earlier = plan.weeks.filter { $0.start < thisWeek }
        let current = plan.weeks.filter { $0.start >= thisWeek }

        if !earlier.isEmpty {
            DisclosureGroup(isExpanded: $showEarlierWeeks) {
                VStack(spacing: Theme.spacing) {
                    ForEach(earlier) { WeekCard(week: $0, number: number(of: $0, in: plan), statuses: statuses, ranKm: plan.runKm(in: $0, runs: training.runs.runs)) }
                }
                .padding(.top, 8)
            } label: {
                SectionLabel(title: "Earlier weeks (\(earlier.count))")
            }
            .tint(Theme.textTertiary)
        }
        ForEach(current) { week in
            WeekCard(week: week, number: number(of: week, in: plan), statuses: statuses, ranKm: plan.runKm(in: week, runs: training.runs.runs), isCurrent: week.start == thisWeek)
        }
    }

    private func number(of week: TrainingPlan.Week, in plan: TrainingPlan) -> Int {
        (plan.weeks.firstIndex(of: week) ?? 0) + 1
    }
}

private struct WeekCard: View {
    let week: TrainingPlan.Week
    let number: Int
    let statuses: [TrainingPlan.Session.ID: TrainingPlan.Status]
    /// Everything run that week, extra runs included.
    let ranKm: Double
    var isCurrent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Week \(number) · \(week.focus)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isCurrent ? Theme.Tint.running : Theme.textPrimary)
                Spacer()
                Text(kmLine)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textTertiary)
            }
            if week.sessions.isEmpty {
                Text("Rest week").font(.caption).foregroundStyle(Theme.textTertiary)
            }
            ForEach(week.sessions) { session in
                let status = statuses[session.id] ?? .upcoming
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: status.icon)
                        .foregroundStyle(status.tint)
                        .font(.footnote)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(session.date.formatted(.dateTime.weekday(.abbreviated).day()))
                                .foregroundStyle(Theme.textTertiary)
                                .frame(width: 52, alignment: .leading)
                            Text(session.title)
                                .foregroundStyle(status == .missed ? Theme.textTertiary : Theme.textPrimary)
                                .strikethrough(status == .missed, color: Theme.textTertiary)
                            Spacer()
                            if case .done(let km) = status {
                                Text(Fmt.km(km)).foregroundStyle(Theme.positive)
                            }
                        }
                        .font(.subheadline)
                        .monospacedDigit()
                        Text(session.details)
                            .font(.caption)
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.leading, 52)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private var kmLine: String {
        ranKm > 0 ? "\(Fmt.km(ranKm)) of \(Fmt.km(week.plannedKm))" : Fmt.km(week.plannedKm)
    }
}

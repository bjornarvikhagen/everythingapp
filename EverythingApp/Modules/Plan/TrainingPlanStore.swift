import Foundation
import Observation
import OSLog

/// Luna's running plan: written from a race goal and the user's running so far, and
/// rewritten from the current week on when the user asks her to adjust it (missed
/// sessions, pain, a bad week). Persisted to UserDefaults.
@Observable
final class TrainingPlanStore {
    private(set) var plan: TrainingPlan?
    private(set) var isWriting = false
    private(set) var errorMessage: String?

    @ObservationIgnored private let client: OpenAIClient?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let logger = Logger(subsystem: "EverythingApp", category: "TrainingPlan")
    private static let storageKey = "trainingPlan.v1"

    init(client: OpenAIClient? = .fromBundle(), defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
        plan = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(TrainingPlan.self, from: $0) }
    }

    /// Fixed plan, no network. For previews.
    init(preview plan: TrainingPlan?) {
        client = nil
        defaults = UserDefaults(suiteName: "previews") ?? .standard
        self.plan = plan
    }

    var isEnabled: Bool { client != nil }

    /// Writes a new plan for `goal`, replacing any current one.
    func build(goal: TrainingPlan.Goal, context: BriefingContext) async -> Bool {
        let starts = TrainingPlan.weekStarts(from: context.now, to: goal.raceDate)
        let prompt = PlanPrompt.build(goal: goal, weekStarts: starts, context: context)
        guard let reply = await ask(prompt) else { return false }
        save(TrainingPlan(
            goal: goal,
            summary: reply.summary,
            weeks: PlanPrompt.weeks(from: reply, weekStarts: starts, now: context.now),
            createdAt: context.now
        ))
        return true
    }

    /// Rewrites the plan from today on, keeping what's already happened.
    func adjust(context: BriefingContext, request: String = "") async -> Bool {
        guard let current = plan else { return false }
        let starts = TrainingPlan.weekStarts(from: context.now, to: current.goal.raceDate)
        guard !starts.isEmpty else { return false }
        let prompt = PlanPrompt.adjust(plan: current, weekStarts: starts, request: request, context: context)
        guard let reply = await ask(prompt) else { return false }

        var updated = current
        let done = Set(current.statuses(runs: context.training.runs.runs, now: context.now).compactMap { id, status in
            if case .done = status { id } else { nil }
        })
        updated.weeks = PlanPrompt.merge(
            kept: current.weeks,
            new: PlanPrompt.weeks(from: reply, weekStarts: starts, now: context.now),
            done: done,
            now: context.now
        )
        updated.summary = reply.summary
        updated.revisedAt = context.now
        updated.revisionNote = reply.note.isEmpty ? nil : reply.note
        save(updated)
        return true
    }

    func delete() {
        plan = nil
        defaults.removeObject(forKey: Self.storageKey)
    }

    private func save(_ new: TrainingPlan) {
        plan = new
        if let data = try? JSONEncoder().encode(new) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    private func ask(_ prompt: String) async -> PlanPrompt.Reply? {
        guard let client, !isWriting else { return nil }
        isWriting = true
        errorMessage = nil
        defer { isWriting = false }
        do {
            return try await client.json(
                PlanPrompt.Reply.self,
                system: PlanPrompt.persona,
                user: prompt,
                schemaName: "training_plan",
                schema: PlanPrompt.schema,
                reasoningEffort: "medium",
                timeout: 180
            )
        } catch {
            logger.error("Training plan failed: \(error)")
            errorMessage = error.localizedDescription
            return nil
        }
    }
}

/// What Luna is told when she writes or adjusts a plan, and how her reply becomes weeks.
enum PlanPrompt {
    struct Reply: Decodable {
        struct Week: Decodable {
            let focus: String
            let sessions: [Session]
        }
        struct Session: Decodable {
            let weekday: Int
            let type: String
            let distance_km: Double
            let details: String
        }
        let summary: String
        let note: String
        let weeks: [Week]
    }

    static let schema: [String: Any] = {
        let object = OpenAIClient.object
        let session = object([
            "weekday": ["type": "integer", "description": "1 = Monday … 7 = Sunday"],
            "type": ["type": "string", "enum": RunType.allCases.map(\.rawValue)],
            "distance_km": ["type": "number"],
            "details": ["type": "string"],
        ])
        let week = object([
            "focus": ["type": "string"],
            "sessions": ["type": "array", "items": session],
        ])
        return object([
            "summary": ["type": "string"],
            "note": ["type": "string"],
            "weeks": ["type": "array", "items": week],
        ])
    }()

    static let persona = """
    You are Luna, the running coach inside the Everything App. You write week-by-week \
    running plans towards a race, for a recreational runner who logs runs by hand.

    Starting point and progression:
    - Start from what the runner actually does now (recent weekly distance, longest run, \
    paces). Week 1 should be close to their current week, not a jump and not a big drop.
    - Read the runner's notes and take them seriously. A runner returning to a distance \
    they've raced before rebuilds faster than a beginner: weekly distance can rise about \
    10–15 % a week and the long run about 1–1.5 km a week. A true beginner stays near 10 % \
    and 0.5–1 km.
    - Keep runs at lengths they already handle: the long run starts near their recent \
    longest run (not far below it), and easy runs aren't much shorter than what they \
    usually run. If the plan has more runs a week than they do now, let the weekly distance \
    grow to fit the extra run rather than splitting the same distance into short runs.
    - A lighter cutback week every 3–4 weeks, and a taper before the race (1 week for \
    5K/10K, 2 for the half, 2–3 for the marathon).

    Long run:
    - It's the key session. With 3 runs a week it can be 40–45 % of the week's distance; \
    with 4–5 runs about 30–35 %.
    - Build it to race-ready length when the plan is long enough: about 16–18 km (at least \
    14) for a half, 30–32 km for a marathon, at or a little over race distance for 5K/10K.

    Paces:
    - Work from the target time when there is one: goal pace = target ÷ race distance. \
    Tempo runs at or slightly faster than goal pace (for 5K/10K targets, a little slower). \
    Intervals faster than goal pace. Long runs and easy runs at a conversational pace from \
    their recent runs. Quality sessions should get closer to goal pace as the plan builds.
    - Compare the target with the runner's current Riegel prediction. If it's a stretch, \
    say so in the summary and plan for it anyway; if it's not realistic in the time \
    available, name a realistic target time and pace the sessions for that instead.

    Sessions:
    - Mostly easy running. One quality session (tempo or intervals) a week, two in the \
    build phase for experienced runners, never on back-to-back days.
    - Take pain seriously: if pain was logged, keep runs below the distance where it shows \
    up until it settles, add rest days, and say so. Never prescribe running through pain.
    - Respect the runner's notes (days that don't work, terrain, niggles).
    - The race goes on race day as type "race" with the race distance.

    Output:
    - weeks: exactly the weeks listed in the request, in order. Each week has a focus \
    ("Base", "Build", "Cutback", "Peak", "Taper", "Race week") and its run sessions only \
    (rest days are simply absent). weekday is 1 = Monday … 7 = Sunday.
    - details: one short line with the pace, e.g. "Conversational, 7:30–7:50 /km" or \
    "3 × 10 min at 6:05 /km, 3 min jog between".
    - summary: 2–3 sentences on the plan's shape, the goal pace, and how realistic the \
    target is, in plain text.
    - note: when adjusting, one or two sentences on what changed and why; otherwise "".

    Adjusting:
    - Build on what the runner actually does. Runs tick sessions off in order whatever the \
    day, and extra runs count. If they run longer than planned without pain and the load is \
    reasonable, raise the coming weeks to meet them instead of pulling them back; if they \
    keep missing sessions, ease off. If load is spiking or pain was logged, say so and hold.
    - No emoji, no markdown.
    """

    static func build(goal: TrainingPlan.Goal, weekStarts: [Date], context: BriefingContext) -> String {
        var lines = header(goal: goal, context: context)
        lines += [""] + weeksList(weekStarts, now: context.now)
        lines += [""] + runningHistory(context)
        lines += ["", "Write the plan."]
        return lines.joined(separator: "\n")
    }

    static func adjust(plan: TrainingPlan, weekStarts: [Date], request: String, context: BriefingContext) -> String {
        var lines = header(goal: plan.goal, context: context)
        lines += ["", "CURRENT PLAN (\(plan.summary))"]
        let statuses = plan.statuses(runs: context.training.runs.runs, now: context.now)
        for week in plan.weeks {
            lines.append("Week of \(LocalDateTime.describe(week.start)) — \(week.focus)")
            for session in week.sessions {
                let status = switch statuses[session.id] {
                case .done(let km): "done, ran \(Fmt.km(km))"
                case .missed: "MISSED"
                case .today: "today"
                default: "planned"
                }
                lines.append("  - \(Fmt.day(session.date)): \(session.title), \(session.details) — \(status)")
            }
        }
        lines += [""] + weeksList(weekStarts, now: context.now)
        lines += [""] + runningHistory(context)
        lines += [
            "",
            request.isEmpty
                ? "Adjust the plan from today on for missed sessions, pain and how training has actually gone."
                : "The runner asks: \(request)\nAdjust the plan from today on.",
        ]
        return lines.joined(separator: "\n")
    }

    private static func header(goal: TrainingPlan.Goal, context: BriefingContext) -> [String] {
        var lines = [
            "Now: \(LocalDateTime.describe(context.now))",
            "GOAL: \(goal.label) on \(LocalDateTime.describe(goal.raceDate)) (\(Fmt.km(goal.race.km)))"
                + (goal.targetTime.map { " — goal pace \(Fmt.pace($0 / goal.race.km))" } ?? ""),
            "Runs per week: \(goal.runsPerWeek)",
        ]
        if !goal.notes.isEmpty { lines.append("Runner's notes: \(goal.notes)") }
        if let prediction = context.training.runs.predictions?.times.first(where: { $0.race == goal.race }) {
            lines.append("Current prediction for this race from recent runs (Riegel): \(Fmt.clock(prediction.time))")
        }
        if let e = context.estimator {
            lines.append("Runner: \(e.age) years, \(e.sex.label.lowercased()), \(Int(e.weightKg)) kg")
        }
        return lines
    }

    private static func weeksList(_ starts: [Date], now: Date) -> [String] {
        var lines = ["WEEKS TO PLAN (\(starts.count)):"]
        for (index, start) in starts.enumerated() {
            let end = TrainingPlan.date(weekStart: start, weekday: 7)
            var line = "\(index + 1). \(start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))) – \(end.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))"
            if index == 0 {
                let weekday = (TrainingCalendar.calendar.component(.weekday, from: now) + 5) % 7 + 1
                line += " (today is weekday \(weekday): only schedule sessions on weekday \(weekday) or later)"
            }
            lines.append(line)
        }
        return lines
    }

    private static func runningHistory(_ context: BriefingContext) -> [String] {
        let history = context.training.runs
        let load = context.training.load(now: context.now)
        var lines = ["RUNNING SO FAR"]
        let weeks = history.weeklyDistance(weeks: 8)
        lines.append("- Weekly km, oldest first: " + weeks.map { Fmt.km($0.km) }.joined(separator: ", "))
        lines.append("- Last 7 days \(Fmt.km(load.acuteKm)); average week \(Fmt.km(load.chronicKm)) (over \(load.chronicWeeks) week\(load.chronicWeeks == 1 ? "" : "s") of logs); load: \(load.status.label)")
        if let longest = history.runs.filter({ $0.date > context.now.addingTimeInterval(-42 * 86_400) }).max(by: { $0.distanceKm < $1.distanceKm }) {
            lines.append("- Longest run in 6 weeks: \(Fmt.km(longest.distanceKm))")
        }
        if let predictions = history.predictions {
            lines.append("- Riegel predictions: " + predictions.times.map { "\($0.race.label) \(Fmt.clock($0.time))" }.joined(separator: ", "))
        }
        if let pattern = load.pattern { lines.append("- Pain pattern: \(pattern.label)") }
        lines.append("- Recent runs, newest first:")
        for run in history.runs.prefix(12) {
            var parts = [Fmt.km(run.distanceKm)]
            if let duration = run.duration { parts.append(Fmt.clock(duration)) }
            if let pace = run.pace { parts.append(Fmt.pace(pace)) }
            if let type = run.runType { parts.append(type.label.lowercased()) }
            if let hr = run.avgHeartRate { parts.append("avg HR \(hr)") }
            if let feel = Fmt.feel(effort: run.effort, painLevel: run.painLevel, painArea: run.painArea) { parts.append(feel) }
            lines.append("  - \(Fmt.day(run.date)): \(parts.joined(separator: ", "))")
        }
        if history.runs.isEmpty { lines.append("  (none logged yet)") }
        return lines
    }

    /// Turns the reply's weeks into dated weeks. Extra weeks are dropped; sessions before
    /// today, on bad weekdays or without distance are skipped.
    static func weeks(from reply: Reply, weekStarts: [Date], now: Date) -> [TrainingPlan.Week] {
        let today = TrainingCalendar.calendar.startOfDay(for: now)
        return zip(weekStarts, reply.weeks).map { start, week in
            let sessions = week.sessions.compactMap { session -> TrainingPlan.Session? in
                guard (1...7).contains(session.weekday), session.distance_km > 0 else { return nil }
                let date = TrainingPlan.date(weekStart: start, weekday: session.weekday)
                guard date >= today else { return nil }
                return TrainingPlan.Session(
                    date: date,
                    type: RunType(rawValue: session.type) ?? .easy,
                    distanceKm: (session.distance_km * 10).rounded() / 10,
                    details: session.details.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
            return TrainingPlan.Week(start: start, focus: week.focus, sessions: sessions.sorted { $0.date < $1.date })
        }
    }

    /// Keeps past weeks, and this week's sessions that are done or dated before today; the
    /// new weeks replace the rest.
    static func merge(kept: [TrainingPlan.Week], new: [TrainingPlan.Week], done: Set<TrainingPlan.Session.ID> = [], now: Date) -> [TrainingPlan.Week] {
        let today = TrainingCalendar.calendar.startOfDay(for: now)
        let thisWeek = TrainingCalendar.weekStart(from: now)
        var weeks = kept.filter { $0.start < thisWeek }
        for var week in new {
            if week.start == thisWeek, let old = kept.first(where: { $0.start == thisWeek }) {
                let keep = old.sessions.filter { $0.date < today || done.contains($0.id) }
                week.sessions = (keep + week.sessions).sorted { $0.date < $1.date }
            }
            weeks.append(week)
        }
        return weeks
    }
}

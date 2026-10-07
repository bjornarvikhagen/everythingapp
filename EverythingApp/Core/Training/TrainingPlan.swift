import Foundation

/// A running plan Luna wrote towards a race: weeks of sessions, checked off against the
/// runs that actually happened.
struct TrainingPlan: Codable, Equatable {
    struct Goal: Codable, Equatable {
        var race: RaceDistance
        var targetTime: TimeInterval?
        var raceDate: Date
        var runsPerWeek: Int
        /// Anything Luna should know: niggles, days that don't work, terrain.
        var notes: String

        /// "10K in 1:05:00" or "Half marathon".
        var label: String {
            targetTime.map { "\(race.label) in \(Fmt.clock($0))" } ?? race.label
        }
    }

    struct Session: Codable, Equatable, Identifiable {
        var id = UUID()
        var date: Date
        var type: RunType
        var distanceKm: Double
        /// "6 × 400 m at 5:40 /km, 90 s jog between"
        var details: String

        /// "Easy 5 km"
        var title: String { "\(type.label) \(Fmt.km(distanceKm))" }
    }

    struct Week: Codable, Equatable, Identifiable {
        var start: Date
        /// "Base", "Build", "Cutback", "Taper"…
        var focus: String
        var sessions: [Session]

        var id: Date { start }
        var plannedKm: Double { sessions.map(\.distanceKm).reduce(0, +) }
    }

    enum Status: Equatable {
        case done(km: Double)
        case missed
        case today
        case upcoming
    }

    var goal: Goal
    var summary: String
    var weeks: [Week]
    var createdAt: Date
    var revisedAt: Date?
    /// What Luna changed on the last adjustment.
    var revisionNote: String?

    var sessions: [Session] { weeks.flatMap(\.sessions) }

    func week(containing date: Date) -> Week? {
        let start = TrainingCalendar.weekStart(from: date)
        return weeks.first { TrainingCalendar.calendar.isDate($0.start, inSameDayAs: start) }
    }

    func daysToRace(now: Date = .now) -> Int {
        let calendar = TrainingCalendar.calendar
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: goal.raceDate)).day ?? 0
    }

    var isFinished: Bool { daysToRace() < 0 }

    /// A logged run and the session it ticked off; nil when it was an extra run.
    struct Match {
        let run: Run
        let session: Session?
    }

    /// Runs tick sessions off in order within each plan week, whatever the day: the week's
    /// first run counts for its first session, the second for the second, and so on. Runs
    /// beyond the week's sessions are extras. Runs from before the plan existed don't count.
    func matches(runs: [Run], now: Date = .now) -> [Match] {
        let calendar = TrainingCalendar.calendar
        let since = calendar.startOfDay(for: createdAt)
        let counted = runs.filter { $0.date >= since && $0.date <= now }.sorted { $0.date < $1.date }
        var result: [Match] = []
        for week in weeks {
            let end = calendar.date(byAdding: .weekOfYear, value: 1, to: week.start)!
            let weekRuns = counted.filter { $0.date >= week.start && $0.date < end }
            let sessions = week.sessions.sorted { $0.date < $1.date }
            for (index, run) in weekRuns.enumerated() {
                result.append(Match(run: run, session: index < sessions.count ? sessions[index] : nil))
            }
        }
        return result
    }

    /// Done sessions carry the distance actually run. Sessions not done yet stay open until
    /// their week is over; only then do they count as missed.
    func statuses(runs: [Run], now: Date = .now) -> [Session.ID: Status] {
        let calendar = TrainingCalendar.calendar
        let today = calendar.startOfDay(for: now)
        var result: [Session.ID: Status] = [:]
        for match in matches(runs: runs, now: now) {
            if let session = match.session { result[session.id] = .done(km: match.run.distanceKm) }
        }
        for week in weeks {
            let end = calendar.date(byAdding: .weekOfYear, value: 1, to: week.start)!
            for session in week.sessions where result[session.id] == nil {
                let day = calendar.startOfDay(for: session.date)
                result[session.id] = end <= today ? .missed : day == today ? .today : .upcoming
            }
        }
        return result
    }

    /// The session to do next: the first open one this week (even if its day has passed),
    /// otherwise the first one after this week.
    func nextSession(runs: [Run], now: Date = .now) -> Session? {
        let statuses = statuses(runs: runs, now: now)
        let thisWeek = TrainingCalendar.weekStart(from: now)
        return sessions
            .filter { $0.date >= thisWeek && (statuses[$0.id] == .today || statuses[$0.id] == .upcoming) }
            .min { $0.date < $1.date }
    }

    /// Distance run in a plan week, extras included.
    func runKm(in week: Week, runs: [Run], now: Date = .now) -> Double {
        let end = TrainingCalendar.calendar.date(byAdding: .weekOfYear, value: 1, to: week.start)!
        return matches(runs: runs, now: now).filter { $0.run.date >= week.start && $0.run.date < end }.map(\.run.distanceKm).reduce(0, +)
    }

    /// A run since the plan was last written that went well past it: noticeably longer
    /// than its session, or a sizeable extra run. Worth rewriting the plan around.
    func overshoot(runs: [Run], now: Date = .now) -> (ran: Double, planned: Double?)? {
        let since = revisedAt ?? createdAt
        for match in matches(runs: runs, now: now).reversed() where match.run.date > since {
            let ran = match.run.distanceKm
            if let session = match.session {
                if ran >= session.distanceKm * 1.3 && ran - session.distanceKm >= 1.5 { return (ran, session.distanceKm) }
            } else if ran >= 3 {
                return (ran, nil)
            }
        }
        return nil
    }

    /// Sessions missed since the plan was last written or adjusted.
    func missedSinceRevision(runs: [Run], now: Date = .now) -> Int {
        let since = revisedAt ?? createdAt
        let statuses = statuses(runs: runs, now: now)
        return sessions.filter { $0.date >= since && statuses[$0.id] == .missed }.count
    }
}

extension TrainingPlan {
    /// Weeks from the one containing `now` up to and including race week.
    static func weekStarts(from now: Date, to raceDate: Date) -> [Date] {
        let first = TrainingCalendar.weekStart(from: now)
        let last = TrainingCalendar.weekStart(from: raceDate)
        var starts: [Date] = []
        var start = first
        while start <= last {
            starts.append(start)
            start = TrainingCalendar.calendar.date(byAdding: .weekOfYear, value: 1, to: start)!
        }
        return starts
    }

    /// The date of `weekday` (1 = Monday … 7 = Sunday) in the week starting `weekStart`.
    static func date(weekStart: Date, weekday: Int) -> Date {
        TrainingCalendar.calendar.date(byAdding: .day, value: min(max(weekday, 1), 7) - 1, to: weekStart)!
    }
}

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

    /// Today's session, or the next one.
    func nextSession(now: Date = .now) -> Session? {
        let today = TrainingCalendar.calendar.startOfDay(for: now)
        return sessions.filter { $0.date >= today }.min { $0.date < $1.date }
    }

    /// Ticks sessions off against actual runs. A run counts for a session on the same day,
    /// or a day either side when that day has no session of its own (moved a run by a day).
    func statuses(runs: [Run], now: Date = .now) -> [Session.ID: Status] {
        let calendar = TrainingCalendar.calendar
        let today = calendar.startOfDay(for: now)
        let sessionDays = Set(sessions.map { calendar.startOfDay(for: $0.date) })
        var unused = runs.filter { $0.date >= (weeks.first?.start ?? .distantFuture) && $0.date <= now }
        var result: [Session.ID: Status] = [:]

        // Same-day matches first, then neighbouring days.
        for pass in 0..<2 {
            for session in sessions where result[session.id] == nil {
                let day = calendar.startOfDay(for: session.date)
                let candidates = unused.indices.filter { index in
                    let runDay = calendar.startOfDay(for: unused[index].date)
                    let gap = abs(calendar.dateComponents([.day], from: day, to: runDay).day ?? 99)
                    return pass == 0 ? gap == 0 : gap == 1 && !sessionDays.contains(runDay)
                }
                if let best = candidates.max(by: { unused[$0].distanceKm < unused[$1].distanceKm }) {
                    result[session.id] = .done(km: unused[best].distanceKm)
                    unused.remove(at: best)
                }
            }
        }

        for session in sessions where result[session.id] == nil {
            let day = calendar.startOfDay(for: session.date)
            result[session.id] = day < today ? .missed : day == today ? .today : .upcoming
        }
        return result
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

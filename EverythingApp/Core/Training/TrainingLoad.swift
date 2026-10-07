import Foundation

/// Injury guard: compares the last 7 days of running with the usual week (the 28-day
/// average), the acute:chronic workload ratio, and looks for patterns in logged pain.
///
/// A ratio around 0.8–1.3 is the usual "sweet spot"; ramping much past 1.5× the usual
/// week is when overuse injuries (shins, ankles, knees) tend to show up.
struct TrainingLoad {
    enum Status {
        /// Under three weeks of history: no baseline to compare with yet.
        case building
        case low, optimal, caution, high

        var label: String {
            switch self {
            case .building: "Building a baseline"
            case .low: "Below your usual"
            case .optimal: "In the sweet spot"
            case .caution: "Ramping up fast"
            case .high: "Spike: injury risk"
            }
        }

        var isWarning: Bool { self == .caution || self == .high }
    }

    /// A run with pain logged afterwards.
    struct PainReport {
        let run: Run
        let level: Int
        let area: String?

        /// "ankle pain 3/10" or "pain 3/10".
        var label: String { "\(area.map { "\($0) pain" } ?? "pain") \(level)/10" }
    }

    /// Pain that keeps coming back above a certain distance.
    struct PainPattern {
        let area: String?
        let thresholdKm: Double
        let painfulAbove: Int
        let runsAbove: Int

        /// "Ankle pain on 3 of 4 runs of 7 km or more"
        var label: String {
            let what = area.map { "\($0.prefix(1).uppercased())\($0.dropFirst()) pain" } ?? "Pain"
            return "\(what) on \(painfulAbove) of \(runsAbove) runs of \(Fmt.km(thresholdKm)) or more"
        }
    }

    /// Distance in the last 7 days.
    let acuteKm: Double
    /// Average weekly distance over the last 28 days, or over the weeks there is history
    /// for when that's less (9 days of logs are not a 4-week average).
    let chronicKm: Double
    /// How many weeks `chronicKm` averages over (1–4).
    let chronicWeeks: Int
    let status: Status
    /// Pain logged in the last 14 days, newest first.
    let recentPain: [PainReport]
    let pattern: PainPattern?

    /// Pain at this level or more counts.
    static let painThreshold = 2

    init(runs: [Run], now: Date = .now) {
        let day: TimeInterval = 86_400
        let weekAgo = now.addingTimeInterval(-7 * day)
        let monthAgo = now.addingTimeInterval(-28 * day)

        acuteKm = runs.filter { $0.date > weekAgo && $0.date <= now }.map(\.distanceKm).reduce(0, +)
        let oldest = runs.map(\.date).min()
        let calendar = TrainingCalendar.calendar
        let weeksOfHistory = oldest.map {
            (calendar.dateComponents([.weekOfYear], from: TrainingCalendar.weekStart(from: $0), to: TrainingCalendar.weekStart(from: now)).weekOfYear ?? 0) + 1
        } ?? 1
        chronicWeeks = min(max(weeksOfHistory, 1), 4)
        chronicKm = runs.filter { $0.date > monthAgo && $0.date <= now }.map(\.distanceKm).reduce(0, +) / Double(chronicWeeks)

        if oldest.map({ now.timeIntervalSince($0) < 21 * day }) ?? true || chronicKm == 0 {
            status = .building
        } else {
            switch acuteKm / chronicKm {
            case ..<0.8: status = .low
            case ..<1.3: status = .optimal
            case ..<1.5: status = .caution
            default: status = .high
            }
        }

        recentPain = runs
            .filter { $0.date > now.addingTimeInterval(-14 * day) && ($0.painLevel ?? 0) >= Self.painThreshold }
            .sorted { $0.date > $1.date }
            .map { PainReport(run: $0, level: $0.painLevel!, area: $0.painArea) }

        pattern = Self.findPattern(runs.filter { $0.date > now.addingTimeInterval(-90 * day) })
    }

    /// Acute:chronic ratio; nil while building a baseline.
    var ratio: Double? {
        status == .building ? nil : acuteKm / chronicKm
    }

    /// Roughly the most the next 7 days should hold to stay out of the danger zone.
    var ceilingKm: Double? {
        status == .building ? nil : (chronicKm * 1.3).rounded()
    }

    /// One line of advice for the current state.
    var advice: String {
        if let pain = recentPain.first, pain.level >= 5 {
            return "You logged \(pain.label) \(Fmt.day(pain.run.date).lowercased()). Rest or cross-train until it settles."
        }
        switch status {
        case .building:
            return "Keep weekly distance steady for three weeks so there's a baseline to compare with."
        case .low:
            return "Room to build: up to \(Fmt.km(ceilingKm ?? 0)) over the next 7 days is still safe."
        case .optimal:
            return "Good balance. Stay under \(Fmt.km(ceilingKm ?? 0)) for the next 7 days."
        case .caution:
            return "You're above your usual week. Keep the next runs easy and short."
        case .high:
            return "Well above your usual week. Take a rest day or two before the next run."
        }
    }

    /// Something worth showing on the dashboard card.
    var needsAttention: Bool {
        status.isWarning || recentPain.contains { $0.level >= 3 } || pattern != nil
    }

    /// Looks for a distance above which pain shows up most of the time and below which it
    /// rarely does, e.g. ankle pain on long runs only.
    private static func findPattern(_ runs: [Run]) -> PainPattern? {
        let painful = runs.filter { ($0.painLevel ?? 0) >= painThreshold }
        guard painful.count >= 2 else { return nil }

        // Try each painful run's distance as the threshold, shortest first.
        for threshold in painful.map(\.distanceKm).sorted() {
            let above = runs.filter { $0.distanceKm >= threshold }
            let below = runs.filter { $0.distanceKm < threshold }
            let painfulAbove = above.filter { ($0.painLevel ?? 0) >= painThreshold }.count
            let painfulBelow = below.filter { ($0.painLevel ?? 0) >= painThreshold }.count
            let rateAbove = Double(painfulAbove) / Double(above.count)
            let rateBelow = below.isEmpty ? 0 : Double(painfulBelow) / Double(below.count)
            if painfulAbove >= 2, rateAbove >= 0.6, rateBelow <= 0.25, !below.isEmpty {
                let areas = painful.filter { $0.distanceKm >= threshold }.compactMap { $0.painArea?.lowercased() }
                let commonArea = Dictionary(grouping: areas, by: { $0 }).max { $0.value.count < $1.value.count }?.key
                return PainPattern(
                    area: commonArea,
                    thresholdKm: (threshold * 2).rounded(.down) / 2,
                    painfulAbove: painfulAbove,
                    runsAbove: above.count
                )
            }
        }
        return nil
    }
}

extension Fmt {
    /// "RPE 7 · left ankle pain 3/10", or nil when nothing was logged.
    static func feel(effort: Int?, painLevel: Int?, painArea: String?) -> String? {
        var parts: [String] = []
        if let effort { parts.append("RPE \(effort)") }
        if let pain = painLevel {
            parts.append(pain == 0 ? "no pain" : "\(painArea.map { "\($0) pain" } ?? "pain") \(pain)/10")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

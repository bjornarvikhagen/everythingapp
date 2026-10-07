import Foundation
import HealthKit
import Observation

struct DailySteps: Identifiable {
    let date: Date
    let count: Int
    var id: Date { date }
}

struct StepsSummary {
    var today: Int
    /// Last 14 days including today, oldest first: enough for the weekly review, which
    /// looks back at the whole previous week.
    var history: [DailySteps]

    /// Last 7 days including today, oldest first.
    var days: [DailySteps] { Array(history.suffix(7)) }

    var average: Int { days.isEmpty ? 0 : days.reduce(0) { $0 + $1.count } / days.count }
}

/// Energy Health measured on a day (from Apple Watch). Basal is resting energy.
struct MeasuredEnergy {
    var active: Double
    var basal: Double
}

/// A running workout recorded in Health (Apple Watch, Strava, Garmin…).
struct HealthRun: Identifiable {
    let id: UUID
    let start: Date
    let duration: TimeInterval
    let distanceKm: Double?
    let avgHeartRate: Int?
    let maxHeartRate: Int?
    let elevationGainM: Double?
    /// The app that recorded it, e.g. "Workout" or "Strava".
    let source: String
}

struct SleepNight: Identifiable {
    /// The evening the night started.
    let date: Date
    let asleep: TimeInterval
    let bedtime: Date
    let wake: Date
    var id: Date { date }
}

struct SleepSummary {
    /// Up to the last 7 nights with data, oldest first.
    var nights: [SleepNight]

    /// The most recent night, if it ended within the last day.
    var lastNight: SleepNight? {
        guard let last = nights.last, last.wake > .now.addingTimeInterval(-86_400) else { return nil }
        return last
    }

    var average: TimeInterval {
        nights.isEmpty ? 0 : nights.reduce(0) { $0 + $1.asleep } / Double(nights.count)
    }
}

/// Reads steps, sleep, Apple Watch energy and runs from Apple Health. Modules observe this; it never writes
/// (except the DEBUG-only sample data helper).
@Observable
final class HealthStore {
    enum Status: Equatable {
        case unavailable
        case notConnected
        case connected
        case failed(String)
    }

    private(set) var status: Status
    private(set) var steps: StepsSummary?
    private(set) var sleep: SleepSummary?
    /// Measured energy per day (start of day), last 14 days. Only days with a resting
    /// (basal) reading are included, which in practice means an Apple Watch was worn.
    private(set) var energy: [Date: MeasuredEnergy] = [:]
    /// Running workouts from the last year, newest first.
    private(set) var runs: [HealthRun] = []

    /// Called after each successful load.
    @ObservationIgnored var onChange: (() -> Void)?

    /// Internal (not private) so the debug sample-data writer in its own file can use it.
    @ObservationIgnored let store = HKHealthStore()
    /// Remembers that the user connected Health, so newly added data types can be
    /// requested automatically instead of dropping the cards back to "connect".
    @ObservationIgnored private let connectedKey = "health.connected"

    static let readTypes: Set<HKObjectType> = [
        HKQuantityType(.stepCount),
        HKCategoryType(.sleepAnalysis),
        HKQuantityType(.activeEnergyBurned),
        HKQuantityType(.basalEnergyBurned),
        HKObjectType.workoutType(),
        HKQuantityType(.heartRate),
        HKQuantityType(.distanceWalkingRunning),
    ]

    init() {
        status = HKHealthStore.isHealthDataAvailable() ? .notConnected : .unavailable
    }

    var statusText: String {
        switch status {
        case .unavailable: "Not available"
        case .notConnected: "Not connected"
        case .connected: "Connected"
        case .failed: "Error"
        }
    }

    /// Reloads data if the user has already been asked for access. Only prompts when they
    /// connected before and new data types have been added since.
    func refresh() async {
        guard status != .unavailable else { return }
        do {
            let request = try await store.statusForAuthorizationRequest(toShare: [], read: Self.readTypes)
            if request == .unnecessary {
                UserDefaults.standard.set(true, forKey: connectedKey)
                try await load()
            } else if UserDefaults.standard.bool(forKey: connectedKey) {
                // Already connected once; only the new data types need asking about.
                await connect()
            } else {
                status = .notConnected
            }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Shows the Health permission sheet (first time only), then loads.
    func connect() async {
        guard status != .unavailable else { return }
        do {
            try await store.requestAuthorization(toShare: [], read: Self.readTypes)
            UserDefaults.standard.set(true, forKey: connectedKey)
            try await load()
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    // HealthKit never reveals whether read access was denied; denied types just return
    // no samples, so the UI shows zero steps / no sleep in that case.
    private func load() async throws {
        async let steps = fetchSteps()
        async let sleep = fetchSleep()
        async let energy = fetchEnergy()
        async let runs = fetchRuns()
        (self.steps, self.sleep, self.energy, self.runs) = try await (steps, sleep, energy, runs)
        status = .connected
        onChange?()
    }

    func measuredEnergy(on day: Date) -> MeasuredEnergy? {
        energy[Calendar.current.startOfDay(for: day)]
    }

    /// Steps on a day in the last two weeks; nil before that or without Health.
    func steps(on day: Date) -> Int? {
        guard let steps else { return nil }
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return steps.today }
        return steps.history.first { calendar.isDate($0.date, inSameDayAs: day) }?.count
    }

    // MARK: - Queries

    /// Daily sums for the last 14 days (today included), oldest first.
    private func dailySums(_ type: HKQuantityTypeIdentifier, unit: HKUnit) async throws -> [(date: Date, value: Double)] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let start = calendar.date(byAdding: .day, value: -13, to: today)!

        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(
                type: HKQuantityType(type),
                predicate: HKQuery.predicateForSamples(withStart: start, end: nil)
            ),
            options: .cumulativeSum,
            anchorDate: today,
            intervalComponents: DateComponents(day: 1)
        )
        let collection = try await descriptor.result(for: store)

        var days: [(date: Date, value: Double)] = []
        collection.enumerateStatistics(from: start, to: .now) { statistics, _ in
            days.append((statistics.startDate, statistics.sumQuantity()?.doubleValue(for: unit) ?? 0))
        }
        return days
    }

    private func fetchSteps() async throws -> StepsSummary {
        let days = try await dailySums(.stepCount, unit: .count())
            .map { DailySteps(date: $0.date, count: Int($0.value)) }
        let todayCount = days.last { Calendar.current.isDateInToday($0.date) }?.count ?? 0
        return StepsSummary(today: todayCount, history: days)
    }

    private func fetchEnergy() async throws -> [Date: MeasuredEnergy] {
        async let activeSums = dailySums(.activeEnergyBurned, unit: .kilocalorie())
        async let basalSums = dailySums(.basalEnergyBurned, unit: .kilocalorie())
        let (active, basal) = try await (activeSums, basalSums)
        let activeByDay = Dictionary(active.map { ($0.date, $0.value) }, uniquingKeysWith: +)
        var result: [Date: MeasuredEnergy] = [:]
        for day in basal where day.value > 0 {
            result[day.date] = MeasuredEnergy(active: activeByDay[day.date] ?? 0, basal: day.value)
        }
        return result
    }

    private func fetchRuns() async throws -> [HealthRun] {
        let start = Calendar.current.date(byAdding: .year, value: -1, to: .now)!
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForWorkouts(with: .running),
            HKQuery.predicateForSamples(withStart: start, end: nil),
        ])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
        )
        let bpm = HKUnit.count().unitDivided(by: .minute())
        return try await descriptor.result(for: store).map { workout in
            let heartRate = workout.statistics(for: HKQuantityType(.heartRate))
            return HealthRun(
                id: workout.uuid,
                start: workout.startDate,
                duration: workout.duration,
                distanceKm: workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?
                    .sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo)),
                avgHeartRate: heartRate?.averageQuantity().map { Int($0.doubleValue(for: bpm).rounded()) },
                maxHeartRate: heartRate?.maximumQuantity().map { Int($0.doubleValue(for: bpm).rounded()) },
                elevationGainM: (workout.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter()),
                source: workout.sourceRevision.source.name
            )
        }
    }

    private func fetchSleep() async throws -> SleepSummary {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -8, to: calendar.startOfDay(for: .now))!

        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(
                type: HKCategoryType(.sleepAnalysis),
                predicate: HKQuery.predicateForSamples(withStart: start, end: nil)
            )],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let samples = try await descriptor.result(for: store)

        let asleepValues = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))
        let asleep = samples.filter { asleepValues.contains($0.value) }

        // Attribute each sample to the evening it belongs to: anything starting before noon
        // counts toward the previous night.
        let byNight = Dictionary(grouping: asleep) {
            calendar.startOfDay(for: $0.startDate.addingTimeInterval(-12 * 3600))
        }
        let nights = byNight.compactMap { date, samples -> SleepNight? in
            // Watch + phone often record the same sleep; merge overlaps so it isn't double counted.
            let intervals = Self.merge(samples.map { DateInterval(start: $0.startDate, end: $0.endDate) })
            guard let first = intervals.first, let last = intervals.last else { return nil }
            return SleepNight(
                date: date,
                asleep: intervals.reduce(0) { $0 + $1.duration },
                bedtime: first.start,
                wake: last.end
            )
        }
        .sorted { $0.date < $1.date }

        return SleepSummary(nights: Array(nights.suffix(7)))
    }

    private static func merge(_ intervals: [DateInterval]) -> [DateInterval] {
        var merged: [DateInterval] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, interval.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    // MARK: - Debug

    #if DEBUG
    /// Writes a week of sample data (see HealthStore+SampleData.swift), then reloads.
    func addSampleData() async {
        do {
            try await writeSampleData()
            try await load()
        } catch {
            status = .failed(error.localizedDescription)
        }
    }
    #endif
}


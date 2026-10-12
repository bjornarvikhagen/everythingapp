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
    /// From the start of the Health history (at least 14 days, so the weekly review sees
    /// the whole previous week) through today, oldest first.
    var history: [DailySteps]

    /// Last 7 days including today, oldest first.
    var days: [DailySteps] { Array(history.suffix(7)) }

    var average: Int { days.isEmpty ? 0 : days.reduce(0) { $0 + $1.count } / days.count }
}

/// Energy an Apple Watch measured on a day. Basal is resting energy.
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
    /// Steps per 15 minutes over the same history, oldest first, empty blocks left out:
    /// finds whether the phone was carried on a logged run.
    private(set) var stepBins: [(date: Date, value: Double)] = []
    private(set) var sleep: SleepSummary?
    /// Apple Watch energy per day (start of day) over the same history. Only days with a
    /// resting (basal) reading from a Watch are included.
    private(set) var energy: [Date: MeasuredEnergy] = [:]
    /// Running workouts from the last year, newest first.
    private(set) var runs: [HealthRun] = []

    /// Where the steps, step blocks and energy above begin.
    private(set) var historyStart: Date?
    /// The oldest logged entry, set by the app model: the history reaches back to it (up
    /// to a year), so every logged day keeps its step and run calories.
    @ObservationIgnored var oldestEntry: Date?

    /// Two weeks, or back to the oldest entry, at most a year.
    private var wantedStart: Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let twoWeeks = calendar.date(byAdding: .day, value: -13, to: today)!
        let yearAgo = calendar.date(byAdding: .year, value: -1, to: today)!
        return max(min(oldestEntry.map { calendar.startOfDay(for: $0) } ?? twoWeeks, twoWeeks), yearAgo)
    }

    /// A back-dated entry reaches before the loaded history.
    var isHistoryShort: Bool { historyStart.map { wantedStart < $0 } ?? false }

    /// Called after each successful load.
    @ObservationIgnored var onChange: (() -> Void)?

    /// Internal (not private) so the debug sample-data writer in its own file can use it.
    @ObservationIgnored let store = HKHealthStore()
    /// Remembers that the user connected Health, so newly added data types can be
    /// requested automatically instead of dropping the cards back to "connect".
    @ObservationIgnored private let connectedKey = "health.connected"

    /// `HKDevice.model` on samples an Apple Watch recorded.
    static let watchModel = "Watch"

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
        let start = wantedStart
        async let steps = fetchSteps(from: start)
        async let stepBins = sums(.stepCount, unit: .count(), from: start, every: DateComponents(minute: 15))
        async let sleep = fetchSleep()
        async let energy = fetchEnergy(from: start)
        async let runs = fetchRuns()
        let bins: [(date: Date, value: Double)]
        (self.steps, bins, self.sleep, self.energy, self.runs) = try await (steps, stepBins, sleep, energy, runs)
        self.stepBins = bins.filter { $0.value > 0 }
        historyStart = start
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

    /// Steps in 15-minute blocks starting inside the interval; nil without Health or
    /// before the history starts.
    func steps(during interval: DateInterval) -> Int? {
        guard let historyStart, interval.start >= historyStart else { return nil }
        // Binary search for the first block in the interval: the history can be a year long.
        var low = 0, high = stepBins.count
        while low < high {
            let mid = (low + high) / 2
            if stepBins[mid].date < interval.start { low = mid + 1 } else { high = mid }
        }
        return Int(stepBins[low...].prefix { $0.date < interval.end }.reduce(0) { $0 + $1.value })
    }

    // MARK: - Queries

    /// Sums per interval (a day unless given) from `start` through now, oldest first.
    /// `only` narrows the samples further, e.g. to one kind of device.
    private func sums(
        _ type: HKQuantityTypeIdentifier, unit: HKUnit, from start: Date,
        every interval: DateComponents = DateComponents(day: 1), only: NSPredicate? = nil
    ) async throws -> [(date: Date, value: Double)] {
        let today = Calendar.current.startOfDay(for: .now)
        let range = HKQuery.predicateForSamples(withStart: start, end: nil)

        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(
                type: HKQuantityType(type),
                predicate: only.map { NSCompoundPredicate(andPredicateWithSubpredicates: [range, $0]) } ?? range
            ),
            options: .cumulativeSum,
            anchorDate: today,
            intervalComponents: interval
        )
        let collection = try await descriptor.result(for: store)

        var result: [(date: Date, value: Double)] = []
        collection.enumerateStatistics(from: start, to: .now) { statistics, _ in
            result.append((statistics.startDate, statistics.sumQuantity()?.doubleValue(for: unit) ?? 0))
        }
        return result
    }

    private func fetchSteps(from start: Date) async throws -> StepsSummary {
        let days = try await sums(.stepCount, unit: .count(), from: start)
            .map { DailySteps(date: $0.date, count: Int($0.value)) }
        let todayCount = days.last { Calendar.current.isDateInToday($0.date) }?.count ?? 0
        return StepsSummary(today: todayCount, history: days)
    }

    /// Only the Watch's own samples: an iPhone also writes resting and active energy, but
    /// from motion alone. It misses a gym session, so those days are better estimated.
    private func fetchEnergy(from start: Date) async throws -> [Date: MeasuredEnergy] {
        let watch = HKQuery.predicateForObjects(withDeviceProperty: HKDevicePropertyKeyModel, allowedValues: [Self.watchModel])
        async let activeSums = sums(.activeEnergyBurned, unit: .kilocalorie(), from: start, only: watch)
        async let basalSums = sums(.basalEnergyBurned, unit: .kilocalorie(), from: start, only: watch)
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


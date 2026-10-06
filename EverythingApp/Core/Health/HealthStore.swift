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
    /// Last 7 days including today, oldest first.
    var days: [DailySteps]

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

/// Reads steps and sleep from Apple Health. Modules observe this; it never writes
/// (except the DEBUG-only sample data helper).
@Observable
final class HealthStore {
    enum Status: Equatable {
        case unavailable
        case notConnected
        case connected
        case failed(String)
    }

    static let stepGoal = 10_000

    private(set) var status: Status
    private(set) var steps: StepsSummary?
    private(set) var sleep: SleepSummary?
    /// Measured energy per day (start of day), last 7 days. Only days with a resting
    /// (basal) reading are included, which in practice means an Apple Watch was worn.
    private(set) var energy: [Date: MeasuredEnergy] = [:]
    /// Running workouts from the last year, newest first.
    private(set) var runs: [HealthRun] = []

    @ObservationIgnored private let store = HKHealthStore()
    /// Remembers that the user connected Health, so newly added data types can be
    /// requested automatically instead of dropping the cards back to "connect".
    @ObservationIgnored private let connectedKey = "health.connected"

    private static let readTypes: Set<HKObjectType> = [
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

    /// Reloads data if the user has already been asked for access. Never shows a prompt.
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
        let steps = try await fetchSteps()
        let sleep = try await fetchSleep()
        let energy = try await fetchEnergy()
        let runs = try await fetchRuns()
        self.steps = steps
        self.sleep = sleep
        self.energy = energy
        self.runs = runs
        status = .connected
    }

    func measuredEnergy(on day: Date) -> MeasuredEnergy? {
        energy[Calendar.current.startOfDay(for: day)]
    }

    // MARK: - Queries

    /// Daily sums for the last 7 days (today included), oldest first.
    private func dailySums(_ type: HKQuantityTypeIdentifier, unit: HKUnit) async throws -> [(date: Date, value: Double)] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let start = calendar.date(byAdding: .day, value: -6, to: today)!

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
        return StepsSummary(today: todayCount, days: days)
    }

    private func fetchEnergy() async throws -> [Date: MeasuredEnergy] {
        let active = try await dailySums(.activeEnergyBurned, unit: .kilocalorie())
        let basal = try await dailySums(.basalEnergyBurned, unit: .kilocalorie())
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
    /// Eight runs over six weeks, including a 5K, a 10K and a half marathon.
    private func addSampleRuns() async throws {
        let plan: [(daysAgo: Int, km: Double, paceSec: Double, hr: Double, climb: Double)] = [
            (40, 5.0, 330, 152, 30), (33, 8.2, 345, 145, 60), (26, 10.0, 318, 160, 75),
            (19, 5.0, 302, 168, 25), (14, 21.1, 340, 154, 140), (9, 6.4, 352, 141, 40),
            (4, 10.0, 309, 163, 70), (1, 5.0, 296, 171, 20),
        ]
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .running
        configuration.locationType = .outdoor
        let calendar = Calendar.current

        for run in plan {
            let day = calendar.date(byAdding: .day, value: -run.daysAgo, to: calendar.startOfDay(for: .now))!
            let start = day.addingTimeInterval(18 * 3600)
            let end = start.addingTimeInterval(run.km * run.paceSec)
            let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
            try await builder.beginCollection(at: start)
            try await builder.addSamples([
                HKQuantitySample(
                    type: HKQuantityType(.distanceWalkingRunning),
                    quantity: HKQuantity(unit: .meter(), doubleValue: run.km * 1000),
                    start: start, end: end
                ),
                HKQuantitySample(
                    type: HKQuantityType(.heartRate),
                    quantity: HKQuantity(unit: .count().unitDivided(by: .minute()), doubleValue: run.hr),
                    start: start, end: end
                ),
            ])
            try await builder.addMetadata([HKMetadataKeyElevationAscended: HKQuantity(unit: .meter(), doubleValue: run.climb)])
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
        }
    }

    /// Writes a week of plausible steps and sleep. The simulator's Health app starts empty,
    /// so this makes the modules testable there. Each call adds another set of samples.
    func addSampleData() async {
        let stepType = HKQuantityType(.stepCount)
        let sleepType = HKCategoryType(.sleepAnalysis)
        let activeType = HKQuantityType(.activeEnergyBurned)
        let basalType = HKQuantityType(.basalEnergyBurned)
        let workoutType = HKObjectType.workoutType()
        let distanceType = HKQuantityType(.distanceWalkingRunning)
        let heartRateType = HKQuantityType(.heartRate)
        do {
            try await store.requestAuthorization(
                toShare: [stepType, sleepType, activeType, basalType, workoutType, distanceType, heartRateType],
                read: Self.readTypes
            )
            try await addSampleRuns()

            let calendar = Calendar.current
            let today = calendar.startOfDay(for: .now)
            var samples: [HKSample] = []

            for offset in 0..<7 {
                let day = calendar.date(byAdding: .day, value: -offset, to: today)!

                // Steps spread over hourly blocks from 08:00, only up to now.
                let perBlock = (Double.random(in: 5_000...13_000) / 7).rounded()
                for block in 0..<7 {
                    let start = day.addingTimeInterval(Double(8 + block * 2) * 3600)
                    let end = start.addingTimeInterval(3600)
                    guard end <= .now else { continue }
                    samples.append(HKQuantitySample(
                        type: stepType,
                        quantity: HKQuantity(unit: .count(), doubleValue: perBlock),
                        start: start,
                        end: end
                    ))
                }

                // Watch-style energy: resting spread over the day so far, plus an active block.
                let dayEnd = min(day.addingTimeInterval(86_400), .now)
                if dayEnd > day {
                    let fraction = dayEnd.timeIntervalSince(day) / 86_400
                    samples.append(HKQuantitySample(
                        type: basalType,
                        quantity: HKQuantity(unit: .kilocalorie(), doubleValue: 1_750 * fraction),
                        start: day, end: dayEnd
                    ))
                    samples.append(HKQuantitySample(
                        type: activeType,
                        quantity: HKQuantity(unit: .kilocalorie(), doubleValue: Double.random(in: 350...900) * fraction),
                        start: day, end: dayEnd
                    ))
                }

                // Sleep for the night leading into `day`: bed 22:30–23:30, wake 06:00–07:45.
                let bed = day.addingTimeInterval(-Double.random(in: 0.5...1.5) * 3600)
                let wake = day.addingTimeInterval(Double.random(in: 6...7.75) * 3600)
                if wake <= .now {
                    samples.append(HKCategorySample(
                        type: sleepType,
                        value: HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                        start: bed,
                        end: wake
                    ))
                }
            }

            try await store.save(samples)
            try await load()
        } catch {
            status = .failed(error.localizedDescription)
        }
    }
    #endif
}

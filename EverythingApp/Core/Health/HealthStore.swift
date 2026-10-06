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

    @ObservationIgnored private let store = HKHealthStore()

    private static let readTypes: Set<HKObjectType> = [
        HKQuantityType(.stepCount),
        HKCategoryType(.sleepAnalysis),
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
            guard request == .unnecessary else {
                status = .notConnected
                return
            }
            try await load()
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    /// Shows the Health permission sheet (first time only), then loads.
    func connect() async {
        guard status != .unavailable else { return }
        do {
            try await store.requestAuthorization(toShare: [], read: Self.readTypes)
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
        self.steps = steps
        self.sleep = sleep
        status = .connected
    }

    // MARK: - Queries

    private func fetchSteps() async throws -> StepsSummary {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let start = calendar.date(byAdding: .day, value: -6, to: today)!

        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(
                type: HKQuantityType(.stepCount),
                predicate: HKQuery.predicateForSamples(withStart: start, end: nil)
            ),
            options: .cumulativeSum,
            anchorDate: today,
            intervalComponents: DateComponents(day: 1)
        )
        let collection = try await descriptor.result(for: store)

        var days: [DailySteps] = []
        collection.enumerateStatistics(from: start, to: .now) { statistics, _ in
            let count = statistics.sumQuantity()?.doubleValue(for: .count()) ?? 0
            days.append(DailySteps(date: statistics.startDate, count: Int(count)))
        }
        let todayCount = days.last { calendar.isDateInToday($0.date) }?.count ?? 0
        return StepsSummary(today: todayCount, days: days)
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
    /// Writes a week of plausible steps and sleep. The simulator's Health app starts empty,
    /// so this makes the modules testable there. Each call adds another set of samples.
    func addSampleData() async {
        let stepType = HKQuantityType(.stepCount)
        let sleepType = HKCategoryType(.sleepAnalysis)
        do {
            try await store.requestAuthorization(toShare: [stepType, sleepType], read: Self.readTypes)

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

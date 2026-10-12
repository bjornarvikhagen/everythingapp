#if DEBUG
import Foundation
import HealthKit

/// Debug-only sample data for the simulator, whose Health app starts empty.
extension HealthStore {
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

    /// Writes a week of plausible steps, sleep, Watch energy and runs. The simulator's
    /// Health app starts empty, so this makes the modules testable there. Each call adds
    /// another set of samples.
    func writeSampleData() async throws {
        let stepType = HKQuantityType(.stepCount)
        let sleepType = HKCategoryType(.sleepAnalysis)
        let activeType = HKQuantityType(.activeEnergyBurned)
        let basalType = HKQuantityType(.basalEnergyBurned)
        let workoutType = HKObjectType.workoutType()
        let distanceType = HKQuantityType(.distanceWalkingRunning)
        let heartRateType = HKQuantityType(.heartRate)
        try await store.requestAuthorization(
            toShare: [stepType, sleepType, activeType, basalType, workoutType, distanceType, heartRateType],
            read: Self.readTypes
        )
        try await addSampleRuns()

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var samples: [HKSample] = []
        // Energy only counts as measured when it comes from a Watch.
        let watch = HKDevice(
            name: "Apple Watch", manufacturer: "Apple Inc.", model: Self.watchModel, hardwareVersion: nil,
            firmwareVersion: nil, softwareVersion: nil, localIdentifier: nil, udiDeviceIdentifier: nil
        )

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

            // Watch energy: resting spread over the day so far, plus an active block.
            let dayEnd = min(day.addingTimeInterval(86_400), .now)
            if dayEnd > day {
                let fraction = dayEnd.timeIntervalSince(day) / 86_400
                samples.append(HKQuantitySample(
                    type: basalType,
                    quantity: HKQuantity(unit: .kilocalorie(), doubleValue: 1_750 * fraction),
                    start: day, end: dayEnd, device: watch, metadata: nil
                ))
                samples.append(HKQuantitySample(
                    type: activeType,
                    quantity: HKQuantity(unit: .kilocalorie(), doubleValue: Double.random(in: 350...900) * fraction),
                    start: day, end: dayEnd, device: watch, metadata: nil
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
    }
}
#endif

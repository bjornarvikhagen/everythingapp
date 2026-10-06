import Foundation
import Observation
import OSLog
import SwiftData

/// Everything the user has logged. Views read `entries`; writes go through `add`/`remove`,
/// which update memory and the SwiftData database together.
@Observable
final class EntryStore {
    /// Newest first.
    private(set) var entries: [LogEntry]

    @ObservationIgnored private let container: ModelContainer?
    @ObservationIgnored private let logger = Logger(subsystem: "EverythingApp", category: "EntryStore")

    /// In-memory only. Used by previews.
    init(entries: [LogEntry] = []) {
        container = nil
        self.entries = entries.sorted { $0.date > $1.date }
    }

    /// Backed by a SwiftData database.
    init(container: ModelContainer) {
        self.container = container
        let descriptor = FetchDescriptor<EntryRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        do {
            entries = try container.mainContext.fetch(descriptor).compactMap(\.entry)
        } catch {
            entries = []
            logger.error("Loading entries failed: \(error)")
        }
    }

    /// The app's on-disk store. Falls back to memory-only if the database can't be opened,
    /// so the app still launches.
    static func persistent() -> EntryStore {
        do {
            return EntryStore(container: try ModelContainer(for: EntryRecord.self))
        } catch {
            Logger(subsystem: "EverythingApp", category: "EntryStore")
                .fault("Opening database failed, running in memory: \(error)")
            return EntryStore()
        }
    }

    func add(_ payloads: [EntryPayload], rawText: String?, date: Date = .now) {
        add(payloads.map { LogEntry(date: date, rawText: rawText, payload: $0) })
    }

    /// Entries may be back-dated, so the list is re-sorted rather than prepended to.
    func add(_ new: [LogEntry]) {
        entries.append(contentsOf: new)
        entries.sort { $0.date > $1.date }

        guard let context = container?.mainContext else { return }
        do {
            for entry in new {
                context.insert(try EntryRecord(entry))
            }
            try context.save()
        } catch {
            logger.error("Saving entries failed: \(error)")
        }
    }

    /// Replaces the entry with the same id (e.g. after editing it).
    func update(_ entry: LogEntry) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        entries[index] = entry
        entries.sort { $0.date > $1.date }

        guard let context = container?.mainContext else { return }
        let id = entry.id
        do {
            let descriptor = FetchDescriptor<EntryRecord>(predicate: #Predicate { $0.id == id })
            if let record = try context.fetch(descriptor).first {
                try record.update(from: entry)
            } else {
                context.insert(try EntryRecord(entry))
            }
            try context.save()
        } catch {
            logger.error("Updating entry failed: \(error)")
        }
    }

    func remove(_ entry: LogEntry) {
        entries.removeAll { $0.id == entry.id }

        guard let context = container?.mainContext else { return }
        let id = entry.id
        do {
            try context.delete(model: EntryRecord.self, where: #Predicate { $0.id == id })
            try context.save()
        } catch {
            logger.error("Deleting entry failed: \(error)")
        }
    }

    // MARK: Queries used by modules

    var workouts: [(entry: LogEntry, workout: Workout)] {
        entries.compactMap { entry -> (entry: LogEntry, workout: Workout)? in
            guard case .workout(let workout) = entry.payload else { return nil }
            return (entry, workout)
        }
    }

    var weights: [(entry: LogEntry, kg: Double)] {
        entries.compactMap { entry -> (entry: LogEntry, kg: Double)? in
            guard case .weight(let kg) = entry.payload else { return nil }
            return (entry, kg)
        }
    }

    /// The latest weigh-in and the one to compare it with: the earlier weigh-in closest to
    /// `days` before it. With sparse data that may be much nearer or further back than
    /// `days`, so callers label the change by the reference's actual date.
    func weightComparison(days: Double = 7) -> (latest: (date: Date, kg: Double), reference: (date: Date, kg: Double))? {
        let all = weights
        guard let latest = all.first else { return nil }
        let target = latest.entry.date.addingTimeInterval(-days * 86_400)
        let earlier = all.dropFirst().filter { !Calendar.current.isDate($0.entry.date, inSameDayAs: latest.entry.date) }
        guard let reference = earlier.min(by: {
            abs($0.entry.date.timeIntervalSince(target)) < abs($1.entry.date.timeIntervalSince(target))
        }) else { return nil }
        return ((latest.entry.date, latest.kg), (reference.entry.date, reference.kg))
    }

    func meals(on day: Date) -> [(entry: LogEntry, meal: Meal)] {
        entries.compactMap { entry -> (entry: LogEntry, meal: Meal)? in
            guard case .meal(let meal) = entry.payload,
                  Calendar.current.isDate(entry.date, inSameDayAs: day) else { return nil }
            return (entry, meal)
        }
    }

    func workoutCount(sinceStartOfWeekContaining date: Date = .now) -> Int {
        guard let start = Calendar.current.dateInterval(of: .weekOfYear, for: date)?.start else { return 0 }
        return workouts.filter { $0.entry.date >= start }.count
    }
}

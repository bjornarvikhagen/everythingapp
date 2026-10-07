import CoreData
import Foundation
import Observation
import OSLog
import SwiftData

/// Everything the user has logged. Views read `entries`; writes go through `add`/`remove`,
/// which update memory and the SwiftData database together.
@Observable
final class EntryStore {
    /// Newest first.
    private(set) var entries: [LogEntry] {
        didSet {
            rebuildDerived()
            onChange?()
        }
    }

    /// Derived once per change rather than on every read (cards read these each render).
    private(set) var workouts: [(entry: LogEntry, workout: Workout)] = []
    private(set) var weights: [(entry: LogEntry, kg: Double)] = []

    /// Called after every change to `entries` (add, edit, delete, reload).
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private let container: ModelContainer?
    @ObservationIgnored private let logger = Logger(subsystem: "EverythingApp", category: "EntryStore")
    @ObservationIgnored private var remoteChanges: NSObjectProtocol?

    /// In-memory only. Used by previews.
    init(entries: [LogEntry] = []) {
        container = nil
        self.entries = entries.sorted { $0.date > $1.date }
        rebuildDerived()
    }

    /// Backed by a SwiftData database. With the iCloud entitlement (see `ICLOUD_SYNC` in
    /// App.xcconfig) SwiftData syncs it through CloudKit; otherwise it stays on device.
    init(container: ModelContainer) {
        self.container = container
        entries = []
        reload()

        // Changes merged in from iCloud: re-read so they show up.
        remoteChanges = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main
        ) { [weak self] _ in
            // Delivered on the main queue (see `queue:` above).
            MainActor.assumeIsolated { self?.reload() }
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

    /// Re-reads the database: after iCloud sync, or entries saved by Siri / Shortcuts.
    func reload() {
        guard let context = container?.mainContext else { return }
        let descriptor = FetchDescriptor<EntryRecord>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        do {
            let loaded = try context.fetch(descriptor).compactMap(\.entry)
            if loaded != entries { entries = loaded }
        } catch {
            logger.error("Loading entries failed: \(error)")
        }
    }

    /// Adds entries whose ids aren't already logged (restoring a backup). Returns how many.
    @discardableResult
    func merge(_ incoming: [LogEntry]) -> Int {
        let known = Set(entries.map(\.id))
        let new = incoming.filter { !known.contains($0.id) }
        if !new.isEmpty { add(new) }
        return new.count
    }

    /// Entries may be back-dated, so the list is re-sorted rather than prepended to.
    /// One assignment, so observers see a single change.
    func add(_ new: [LogEntry]) {
        entries = (entries + new).sorted { $0.date > $1.date }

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
        var updated = entries
        updated[index] = entry
        entries = updated.sorted { $0.date > $1.date }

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

    private func rebuildDerived() {
        workouts = entries.compactMap { entry -> (entry: LogEntry, workout: Workout)? in
            guard case .workout(let workout) = entry.payload else { return nil }
            return (entry, workout)
        }
        weights = entries.compactMap { entry -> (entry: LogEntry, kg: Double)? in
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

    /// Workouts other than plain runs (gym, mixed sessions, rides, swims…), newest first.
    var nonRunWorkouts: [(entry: LogEntry, workout: Workout)] {
        workouts.filter { !$0.workout.isRunOnly }
    }

    func nonRunWorkoutCount(sinceStartOfWeekContaining date: Date = .now) -> Int {
        guard let start = Calendar.current.dateInterval(of: .weekOfYear, for: date)?.start else { return 0 }
        return nonRunWorkouts.filter { $0.entry.date >= start }.count
    }
}

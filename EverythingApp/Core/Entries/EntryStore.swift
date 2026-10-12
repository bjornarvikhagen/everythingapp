import CoreData
import Foundation
import Observation
import OSLog
import SwiftData

/// Everything the user has logged. Views read `entries`; writes go through `log`, `add`,
/// `update` and `remove`, which update memory and the SwiftData database together.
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
    /// Workouts other than plain runs (gym, mixed sessions, rides, swims…), newest first.
    private(set) var nonRunWorkouts: [(entry: LogEntry, workout: Workout)] = []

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

    // Siri logging makes a short-lived store each time; don't leave its observer behind.
    isolated deinit {
        remoteChanges.map(NotificationCenter.default.removeObserver)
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
    func add(_ new: [LogEntry]) {
        save(updated: [], inserted: new)
    }

    /// Replaces the entry with the same id (e.g. after editing it).
    func update(_ entry: LogEntry) {
        guard entries.contains(where: { $0.id == entry.id }) else { return }
        save(updated: [entry], inserted: [])
    }

    /// How close together two workouts must be to count as one session.
    static let sessionWindow: TimeInterval = 3600

    /// Saves freshly logged entries. A workout within an hour of one already logged is
    /// added to that session instead of becoming its own entry, so a gym session can be
    /// logged exercise by exercise; ids in `separate` are always saved on their own.
    @discardableResult
    func log(_ new: [LogEntry], keepingSeparate separate: Set<LogEntry.ID> = []) -> (added: [LogEntry], appended: [LogEntry]) {
        var appended: [LogEntry] = []
        var added: [LogEntry] = []
        for entry in new {
            guard case .workout(let workout) = entry.payload, !separate.contains(entry.id),
                  let match = workoutSession(near: entry.date) else {
                added.append(entry)
                continue
            }
            // Two new workouts can land in the same session: build on the first's result.
            var session = appended.first { $0.id == match.id } ?? match
            guard case .workout(let existing) = session.payload else {
                added.append(entry)
                continue
            }
            session.payload = .workout(existing.appending(workout))
            session.date = min(session.date, entry.date)
            session.rawText = [session.rawText, entry.rawText].compactMap { $0 }.joined(separator: "\n")
            appended.removeAll { $0.id == session.id }
            appended.append(session)
        }
        save(updated: appended, inserted: added)
        return (added, appended)
    }

    /// The logged workout a new one at `date` would be added to: the closest one within
    /// `sessionWindow`.
    func workoutSession(near date: Date) -> LogEntry? {
        workouts
            .map(\.entry)
            .filter { abs($0.date.timeIntervalSince(date)) <= Self.sessionWindow }
            .min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    /// One assignment, so observers see a single change, then one database save.
    private func save(updated: [LogEntry], inserted: [LogEntry]) {
        let replacements = Dictionary(updated.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        entries = (entries.map { replacements[$0.id] ?? $0 } + inserted).sorted { $0.date > $1.date }

        guard let context = container?.mainContext else { return }
        do {
            for entry in updated {
                let id = entry.id
                let descriptor = FetchDescriptor<EntryRecord>(predicate: #Predicate { $0.id == id })
                if let record = try context.fetch(descriptor).first {
                    try record.update(from: entry)
                } else {
                    context.insert(try EntryRecord(entry))
                }
            }
            for entry in inserted {
                context.insert(try EntryRecord(entry))
            }
            try context.save()
        } catch {
            logger.error("Saving entries failed: \(error)")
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

    private func rebuildDerived() {
        workouts = entries.compactMap { entry -> (entry: LogEntry, workout: Workout)? in
            guard case .workout(let workout) = entry.payload else { return nil }
            return (entry, workout)
        }
        weights = entries.compactMap { entry -> (entry: LogEntry, kg: Double)? in
            guard case .weight(let kg) = entry.payload else { return nil }
            return (entry, kg)
        }
        nonRunWorkouts = workouts.filter { !$0.workout.isRunOnly }
    }

    // MARK: Queries used by modules

    /// The latest weigh-in and the one to compare it with: the earlier weigh-in closest to
    /// `days` before it. With sparse data that may be much nearer or further back than
    /// `days`, so callers label the change by the reference's actual date.
    func weightComparison(days: Double = 7) -> (latest: (date: Date, kg: Double), reference: (date: Date, kg: Double))? {
        guard let latest = weights.first else { return nil }
        let target = latest.entry.date.addingTimeInterval(-days * 86_400)
        let earlier = weights.dropFirst().filter { !Calendar.current.isDate($0.entry.date, inSameDayAs: latest.entry.date) }
        guard let reference = earlier.min(by: {
            abs($0.entry.date.timeIntervalSince(target)) < abs($1.entry.date.timeIntervalSince(target))
        }) else { return nil }
        return ((latest.entry.date, latest.kg), (reference.entry.date, reference.kg))
    }

    func meals(on day: Date) -> [(entry: LogEntry, meal: Meal)] {
        guard let interval = Calendar.current.dateInterval(of: .day, for: day) else { return [] }
        return entries.compactMap { entry -> (entry: LogEntry, meal: Meal)? in
            guard case .meal(let meal) = entry.payload, interval.contains(entry.date) else { return nil }
            return (entry, meal)
        }
    }

    func nonRunWorkoutCount(sinceStartOfWeekContaining date: Date = .now) -> Int {
        let start = TrainingCalendar.weekStart(from: date)
        return nonRunWorkouts.count { $0.entry.date >= start }
    }
}

// MARK: Session titles

extension EntryStore {
    /// Sessions that grew from a new log get a title for the whole session; otherwise the
    /// first log's ("Chest press") sticks. Titles the person set are kept, and so is a
    /// session edited in the meantime. Returns the sessions as saved.
    @discardableResult
    func retitle(_ sessions: [LogEntry], using service: any StructuringService) async -> [LogEntry] {
        var saved: [LogEntry] = []
        for session in sessions {
            let title = try? await service.title(for: session)
            saved.append(title.map { rename(session, to: $0) } ?? session)
        }
        return saved
    }

    /// One-off: sessions logged in pieces before retitling existed kept their first piece's
    /// title. Each piece's text is on its own line, so those are the multi-line ones. Tried
    /// again on the next launch if the AI can't be reached.
    func retitleSessionsLoggedInPieces(using service: any StructuringService, defaults: UserDefaults = .standard) async {
        let key = "workouts.retitledSessionsLoggedInPieces"
        guard !defaults.bool(forKey: key) else { return }
        let grown = workouts.map(\.entry).filter { entry in
            guard case .workout(let workout) = entry.payload else { return false }
            return workout.titleIsCustom != true
                && workout.exercises.count + workout.cardio.count > 1
                && entry.rawText?.contains("\n") == true
        }
        for session in grown {
            guard let title = try? await service.title(for: session) else { return }
            rename(session, to: title)
        }
        defaults.set(true, forKey: key)
    }

    /// Saves the session under its new title, unless the person named it or it changed
    /// while the title was being written.
    @discardableResult
    private func rename(_ session: LogEntry, to title: String?) -> LogEntry {
        guard let title, case .workout(var workout) = session.payload, workout.titleIsCustom != true,
              title != workout.title, entries.first(where: { $0.id == session.id })?.payload == session.payload
        else { return session }
        workout.title = title
        var renamed = session
        renamed.payload = .workout(workout)
        update(renamed)
        return renamed
    }
}

private extension StructuringService {
    /// Nil for anything but a workout the AI may name.
    func title(for session: LogEntry) async throws -> String? {
        guard case .workout(let workout) = session.payload, workout.titleIsCustom != true else { return nil }
        return try await title(for: workout)
    }
}

import Foundation
import SwiftData

/// Database row for a `LogEntry`.
///
/// The typed payload is stored as JSON rather than as SwiftData relationships, so
/// `Workout`, `Meal` etc. can evolve freely without schema migrations. `kind` is kept
/// as its own column so entries can be filtered without decoding.
///
/// CloudKit-compatible: no unique constraints and a default for every attribute.
@Model
final class EntryRecord {
    var id: UUID = UUID()
    var date: Date = Date.now
    var rawText: String?
    var kind: String = ""
    var payload: Data = Data()

    // Made once: every record is decoded at launch and on each iCloud change.
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()

    init(_ entry: LogEntry) throws {
        id = entry.id
        date = entry.date
        rawText = entry.rawText
        kind = entry.payload.kind.rawValue
        payload = try Self.encoder.encode(entry.payload)
    }

    func update(from entry: LogEntry) throws {
        date = entry.date
        rawText = entry.rawText
        kind = entry.payload.kind.rawValue
        payload = try Self.encoder.encode(entry.payload)
    }

    /// Nil if the payload no longer decodes (e.g. after an incompatible model change).
    var entry: LogEntry? {
        guard let decoded = try? Self.decoder.decode(EntryPayload.self, from: payload) else { return nil }
        return LogEntry(id: id, date: date, rawText: rawText, payload: decoded)
    }
}

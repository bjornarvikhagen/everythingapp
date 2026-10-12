import SwiftUI

/// Turns free-form text into typed entries, for example:
///
///     2x10 34kg seated rows
///     2x12 20kg lat pulldowns, and i ran 10km in 1h
///
/// becomes one `.workout` with two exercises and a 10 km run.
///
/// The UI only depends on this protocol: `OpenAIStructuringService` when an API key is
/// configured, otherwise the offline `MockStructuringService`.
protocol StructuringService {
    /// Display name shown in Settings.
    var name: String { get }

    /// `images`: JPEG photos to read alongside the text, e.g. a plate of food.
    func structure(_ text: String, images: [Data], as kind: EntryKind) async throws -> [StructuredEntry]

    /// Applies a described change to a logged workout, e.g. "last set of rows was 36 kg,
    /// add 3x8 dips". Returns the whole revised workout for the user to accept or reject.
    func revise(_ workout: Workout, instruction: String) async throws -> Workout

    /// A short title for the whole session, e.g. once more exercises were added to it.
    /// Nil keeps the current one.
    func title(for workout: Workout) async throws -> String?
}

enum StructuringServices {
    /// OpenAI when a key is configured, otherwise the offline mock.
    static func configured() -> any StructuringService {
        OpenAIStructuringService.fromBundle() ?? MockStructuringService()
    }
}

extension StructuringService {
    func structure(_ text: String, as kind: EntryKind) async throws -> [StructuredEntry] {
        try await structure(text, images: [], as: kind)
    }
}

/// One entry pulled out of the text, plus when it happened if the text said so
/// ("tuesday last week at 18:00"). A nil date means "now".
nonisolated struct StructuredEntry: Hashable {
    var payload: EntryPayload
    var date: Date?
}

extension EnvironmentValues {
    @Entry var structuringService: any StructuringService = MockStructuringService()
}

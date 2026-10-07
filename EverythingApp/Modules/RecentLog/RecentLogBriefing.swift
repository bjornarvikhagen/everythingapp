import Foundation

enum RecentLogBriefing {
    static var module: ModuleBriefing { ModuleBriefing(daily: { daily($0) }) }

    /// Free-text notes the user logged recently.
    static func daily(_ c: BriefingContext) -> [String] {
        let notes = c.entries.prefix(20).compactMap { entry -> String? in
            guard case .note(let text) = entry.payload else { return nil }
            return "\(Fmt.day(entry.date)): \(text)"
        }
        guard !notes.isEmpty else { return [] }
        return ["NOTES", "- Recent: " + notes.prefix(2).joined(separator: " | ")]
    }
}

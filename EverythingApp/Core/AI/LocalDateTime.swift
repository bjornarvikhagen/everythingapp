import Foundation

/// The plain local-time format exchanged with the LLM ("2026-09-29T18:00"). Keeping
/// timezones out of it avoids the model doing UTC arithmetic.
nonisolated enum LocalDateTime {
    private static let describer = formatter("EEEE yyyy-MM-dd HH:mm")
    private static let minutes = formatter("yyyy-MM-dd'T'HH:mm")
    private static let seconds = formatter("yyyy-MM-dd'T'HH:mm:ss")

    /// "Tuesday 2026-10-06 12:55"
    static func describe(_ date: Date) -> String {
        describer.string(from: date)
    }

    /// Parses "yyyy-MM-ddTHH:mm" (seconds optional) in the current timezone.
    static func parse(_ string: String) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        return minutes.date(from: trimmed) ?? seconds.date(from: trimmed)
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        // Follows the device if the timezone changes while the app is running.
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = format
        return formatter
    }
}

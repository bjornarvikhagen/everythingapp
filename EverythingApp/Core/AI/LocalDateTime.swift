import Foundation

/// The plain local-time format exchanged with the LLM ("2026-09-29T18:00"). Keeping
/// timezones out of it avoids the model doing UTC arithmetic.
nonisolated enum LocalDateTime {
    /// "Tuesday 2026-10-06 12:55"
    static func describe(_ date: Date) -> String {
        formatter("EEEE yyyy-MM-dd HH:mm").string(from: date)
    }

    /// Parses "yyyy-MM-ddTHH:mm" (seconds optional) in the current timezone.
    static func parse(_ string: String) -> Date? {
        let trimmed = string.trimmingCharacters(in: .whitespaces)
        return formatter("yyyy-MM-dd'T'HH:mm").date(from: trimmed)
            ?? formatter("yyyy-MM-dd'T'HH:mm:ss").date(from: trimmed)
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = format
        return formatter
    }
}

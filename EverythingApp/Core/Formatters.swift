import Foundation

nonisolated enum Fmt {
    static func currency(_ value: Double, code: String = "NOK") -> String {
        value.formatted(.currency(code: code).precision(.fractionLength(0)))
    }

    static func signedCurrency(_ value: Double, code: String = "NOK") -> String {
        value.formatted(.currency(code: code).precision(.fractionLength(0)).sign(strategy: .always()))
    }

    /// `0.0123` → "+1.23 %"
    static func signedPercent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(2)).sign(strategy: .always()))
    }

    static func kg(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1)))) kg"
    }

    static func signedKg(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...1)).sign(strategy: .always()))) kg"
    }

    /// "80 kg × 5", or "12 reps" for bodyweight.
    static func lift(_ weightKg: Double?, reps: Int) -> String {
        weightKg.map { "\(Fmt.kg($0)) × \(reps)" } ?? "\(reps) reps"
    }

    static func km(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0...2)))) km"
    }

    static func number(_ value: Int) -> String {
        value.formatted()
    }

    /// 3725 → "1h 02m", 1500 → "25 min"
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        return h > 0 ? "\(h)h \(String(format: "%02d", m))m" : "\(m) min"
    }

    /// Race-clock style: 1475 → "24:35", 6312 → "1:45:12"
    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// Seconds per km → "6:00 /km"
    static func pace(_ secondsPerKm: Double) -> String {
        let total = Int(secondsPerKm.rounded())
        return "\(total / 60):\(String(format: "%02d", total % 60)) /km"
    }

    /// Swaps the spaces inside amounts ("NOK 84 482", "82.1 kg") for non-breaking ones, so
    /// free text (e.g. from the LLM) never wraps in the middle of a number.
    static func keepingNumbersTogether(_ text: String) -> String {
        var result = text
        for regex in numberSpacing {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: "\u{00A0}"
            )
        }
        return result
    }

    /// Compiled once: this runs on every render of Luna's text.
    private static let numberSpacing: [NSRegularExpression] = [
        #"(?<=\d)[ \x{202F}](?=\d{3}(?!\d))"#,                           // 84 482
        #"(?<=\b(?:NOK|kr|USD|EUR))\s+(?=[+\-−]?\d)"#,                   // NOK 84
        #"(?<=\d)\s+(?=(?:NOK|kr|kg|km|kcal|min|g|h)\b|%)"#,              // 82.1 kg
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    /// "RPE 7 · left ankle pain 3/10", or nil when nothing was logged.
    static func feel(effort: Int?, painLevel: Int?, painArea: String?) -> String? {
        var parts: [String] = []
        if let effort { parts.append("RPE \(effort)") }
        if let pain = painLevel {
            parts.append(pain == 0 ? "no pain" : "\(painArea.map { "\($0) pain" } ?? "pain") \(pain)/10")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// "Today", "Yesterday", otherwise "Mon 6 Oct".
    static func day(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    /// `day(_:)` for mid-sentence use: "today", "yesterday", "Mon 6 Oct".
    static func dayInSentence(_ date: Date) -> String {
        let calendar = Calendar.current
        return calendar.isDateInToday(date) || calendar.isDateInYesterday(date) ? day(date).lowercased() : day(date)
    }
}

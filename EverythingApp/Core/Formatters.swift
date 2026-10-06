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
        let nbsp = "\u{00A0}"
        let rules = [
            #"(?<=\d)[ \x{202F}](?=\d{3}(?!\d))"#,                           // 84 482
            #"(?<=\b(?:NOK|kr|USD|EUR))\s+(?=[+\-−]?\d)"#,                   // NOK 84
            #"(?<=\d)\s+(?=(?:NOK|kr|kg|km|kcal|min|g|h)\b|%)"#,              // 82.1 kg
        ]
        var result = text
        for pattern in rules {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: nbsp
            )
        }
        return result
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
}

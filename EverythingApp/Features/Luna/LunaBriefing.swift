import Foundation

/// The daily briefing Luna writes her greeting from: the time, the last visit, FT
/// headlines, then whatever each dashboard module contributes (see `ModuleBriefing`).
struct LunaBriefing {
    var context: BriefingContext
    var lastVisit: Date?
    var previousMessage: String?
    var topStories: [NewsStory] = []
    var marketStories: [NewsStory] = []

    private var now: Date { context.now }

    var text: String {
        var lines: [String] = []
        lines.append("Now: \(LocalDateTime.describe(now)) (\(TimeZone.current.identifier)), \(partOfDay).")
        if let lastVisit {
            lines.append("Last visit: \(LocalDateTime.describe(lastVisit)) (\(ago(lastVisit)) ago).")
        } else {
            lines.append("Last visit: none, this is the first visit.")
        }
        if let previousMessage {
            lines.append("Your previous greeting (don't repeat it): \"\(previousMessage)\"")
        }
        lines.append("")
        lines += newsSection

        for module in ModuleRegistry.all {
            let section = module.briefing.daily?(context) ?? []
            if !section.isEmpty {
                lines.append("")
                lines += section
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Markets first (that's the focus), then the FT's top stories, deduplicated. Numbered
    /// 1… in the prompt; Luna cites stories by that number.
    var numberedStories: [NewsStory] {
        let markets = Array(marketStories.prefix(6))
        let seen = Set(markets.map(\.id))
        return markets + topStories.prefix(8).filter { !seen.contains($0.id) }
    }

    private var newsSection: [String] {
        let stories = numberedStories
        guard !stories.isEmpty else { return ["NEWS: headlines unavailable right now."] }
        let marketCount = min(marketStories.count, 6)
        var lines = ["NEWS (Financial Times). Cite stories by number."]
        for (index, story) in stories.enumerated() {
            if index == 0 && marketCount > 0 { lines.append("- Markets:") }
            if index == marketCount { lines.append("- Top stories:") }
            let age = story.published.map { " (\(ago($0)) ago)" } ?? ""
            let summary = story.summary.isEmpty ? "" : " — \(story.summary)"
            lines.append("  [\(index + 1)] \(story.title)\(summary)\(age)")
        }
        return lines
    }

    private var partOfDay: String {
        switch Calendar.current.component(.hour, from: now) {
        case 5..<12: "morning"
        case 12..<17: "afternoon"
        case 17..<22: "evening"
        default: "night"
        }
    }

    private func ago(_ date: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 48 * 60 { return "\(minutes / 60) h" }
        return "\(minutes / 1440) days"
    }
}

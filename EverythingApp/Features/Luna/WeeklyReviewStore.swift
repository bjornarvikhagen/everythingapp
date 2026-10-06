import Foundation
import Observation
import OSLog
import UserNotifications

/// Luna's weekly review: written once per week from the week's training, body, energy,
/// sleep and portfolio numbers. On the week's last day it covers the current week,
/// otherwise the previous full week.
@Observable
final class WeeklyReviewStore {
    struct Review: Codable, Equatable {
        var weekStart: Date
        var weekEnd: Date
        var headline: String
        var summary: String
        var highlights: [String]
        var createdAt: Date
    }

    private(set) var review: Review?
    private(set) var isWriting = false

    @ObservationIgnored private let client: OpenAIClient?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let logger = Logger(subsystem: "EverythingApp", category: "WeeklyReview")
    private static let storageKey = "weeklyReview.v1"

    init(client: OpenAIClient? = .fromBundle(), defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
        review = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(Review.self, from: $0) }
    }

    /// Fixed review, no network. For previews.
    init(preview review: Review?) {
        client = nil
        defaults = UserDefaults(suiteName: "previews") ?? .standard
        self.review = review
    }

    var isEnabled: Bool { client != nil }

    /// The week to review right now.
    static func targetWeek(now: Date = .now) -> DateInterval {
        let calendar = Calendar.current
        let current = calendar.dateInterval(of: .weekOfYear, for: now)!
        let lastDay = current.end.addingTimeInterval(-1)
        if calendar.isDate(now, inSameDayAs: lastDay) {
            return DateInterval(start: current.start, end: now)
        }
        let previousStart = calendar.date(byAdding: .weekOfYear, value: -1, to: current.start)!
        return DateInterval(start: previousStart, end: current.start)
    }

    func refreshIfNeeded(entries: EntryStore, portfolio: PortfolioStore, health: HealthStore, profile: ProfileStore, force: Bool = false) async {
        guard let client, !isWriting else { return }
        let week = Self.targetWeek()
        if !force, let review, Calendar.current.isDate(review.weekStart, inSameDayAs: week.start) {
            return
        }

        isWriting = true
        defer { isWriting = false }

        let briefing = WeeklyBriefing(
            week: week,
            entries: entries.entries,
            exercises: entries.exerciseHistories,
            portfolio: portfolio.snapshot,
            health: health,
            estimator: profile.estimator(using: entries)
        )
        do {
            let reply = try await client.json(
                Reply.self,
                system: Self.persona,
                user: briefing.text,
                schemaName: "weekly_review",
                schema: Self.schema
            )
            let new = Review(
                weekStart: week.start,
                weekEnd: week.end,
                headline: reply.headline.trimmingCharacters(in: .whitespacesAndNewlines),
                summary: reply.summary.trimmingCharacters(in: .whitespacesAndNewlines),
                highlights: reply.highlights.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
                createdAt: .now
            )
            review = new
            if let data = try? JSONEncoder().encode(new) {
                defaults.set(data, forKey: Self.storageKey)
            }
        } catch {
            logger.error("Weekly review failed: \(error)")
        }
    }

    // MARK: Reminder

    private static let reminderID = "weekly-review"

    /// Sunday 19:00, repeating. Returns false if notifications aren't allowed.
    static func setReminder(_ on: Bool) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [reminderID])
        guard on else { return true }
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }

        let content = UNMutableNotificationContent()
        content.title = "Your week, reviewed"
        content.body = "Luna has looked back at your training, body and money this week."
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 19, minute: 0, weekday: 1), repeats: true)
        try? await center.add(UNNotificationRequest(identifier: reminderID, content: content, trigger: trigger))
        return true
    }

    // MARK: Prompt

    private struct Reply: Decodable {
        let headline: String
        let summary: String
        let highlights: [String]
    }

    private static let schema = OpenAIClient.object([
        "headline": ["type": "string"],
        "summary": ["type": "string"],
        "highlights": ["type": "array", "items": ["type": "string"]],
    ])

    private static let persona = """
    You are Luna, the voice of the Everything App. Write the user's weekly review from the \\
    week's numbers: a coach and a friend looking back at the week together.

    Running is the user's main focus: lead with it (distance vs the week before, the key \
    runs, pace and heart rate trends, new records, and what the race predictions say). Then \
    cover the rest: training (sessions, what improved, new personal bests, \\
    compared with the week before), body weight, food and energy balance, sleep and steps, \\
    and the portfolio's move. Notice patterns and give one concrete, kind suggestion for next \\
    week. If a section has no data, skip it rather than inventing anything.

    Rules:
    - Use only facts from the briefing. Compute differences from its numbers. Calorie burn \\
    figures are estimates unless marked as measured.
    - headline: 3 to 7 words, no emoji, no trailing period.
    - summary: 3 to 5 sentences, warm and specific, plain text.
    - highlights: 3 to 5 short bullet lines (no leading dash), each one concrete fact or win.
    - Don't address the user by name. No emoji, no markdown.
    """
}

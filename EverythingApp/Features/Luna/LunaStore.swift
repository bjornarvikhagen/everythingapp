import Foundation
import Observation
import OSLog

/// Luna writes the dashboard's title, a short message, and a markets briefing (one or two
/// FT stories retold in her own words) from a briefing of the day. The latest greeting and
/// "last visit" memory are kept in UserDefaults, so everything shows instantly on launch
/// while a new one is written.
@Observable
final class LunaStore {
    struct Greeting: Codable, Equatable {
        var headline: String
        var message: String
        var createdAt: Date
        /// Number of log entries when written; a change means there's news to react to.
        var entryCount: Int
        /// The Briefing screen. Optional so greetings saved by older builds still decode.
        var stories: [BriefingStory]?
    }

    /// One news story, retold by Luna, with the FT article it's based on.
    struct BriefingStory: Codable, Equatable, Identifiable {
        var title: String
        var body: String
        var sourceTitle: String
        var link: URL?
        var published: Date?

        var id: String { title + sourceTitle }
    }

    private struct Memory: Codable {
        var greeting: Greeting?
        var lastVisit: Date?
        var lastPortfolioTotal: Double?
    }

    /// A greeting younger than this is reused unless the log changed.
    static let freshFor: TimeInterval = 60 * 60

    private(set) var greeting: Greeting?
    private(set) var isThinking = false

    @ObservationIgnored private let client: OpenAIClient?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var memory: Memory
    @ObservationIgnored private let logger = Logger(subsystem: "EverythingApp", category: "Luna")
    private static let storageKey = "luna.memory.v1"

    init(client: OpenAIClient? = .fromBundle(), defaults: UserDefaults = .standard) {
        self.client = client
        self.defaults = defaults
        memory = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(Memory.self, from: $0) } ?? Memory()
        greeting = memory.greeting
    }

    /// Fixed greeting, no network. For previews.
    init(preview greeting: Greeting) {
        client = nil
        defaults = UserDefaults(suiteName: "previews") ?? .standard
        memory = Memory(greeting: greeting)
        self.greeting = greeting
    }

    /// Writes a new greeting if the current one is stale, the log changed, or `force` is set.
    func refresh(entries: EntryStore, portfolio: PortfolioStore, health: HealthStore, profile: ProfileStore, force: Bool = false) async {
        guard let client, !isThinking else { return }
        let entryCount = entries.entries.count
        if !force, let greeting, greeting.entryCount == entryCount,
           Date.now.timeIntervalSince(greeting.createdAt) < Self.freshFor {
            return
        }

        isThinking = true
        defer { isThinking = false }

        // Best effort: without headlines Luna writes a general welcome and no stories.
        let news = try? await FTNews.headlines()
        let briefing = LunaBriefing(
            entries: entries.entries,
            portfolio: portfolio.snapshot,
            steps: health.status == .connected ? health.steps : nil,
            sleep: health.status == .connected ? health.sleep : nil,
            lastVisit: memory.lastVisit,
            lastPortfolioTotal: memory.lastPortfolioTotal,
            previousMessage: memory.greeting?.message,
            estimator: profile.estimator(using: entries),
            measuredToday: health.measuredEnergy(on: .now),
            healthRuns: health.runs,
            topStories: news?.top ?? [],
            marketStories: news?.markets ?? []
        )

        do {
            let reply = try await client.json(
                Reply.self,
                system: Self.persona,
                user: briefing.text,
                schemaName: "luna_greeting",
                schema: Self.schema
            )
            let sources = briefing.numberedStories
            let stories = reply.briefing.prefix(2).compactMap { item -> BriefingStory? in
                // `source` is the story's number in the briefing (1-based).
                guard sources.indices.contains(item.source - 1) else { return nil }
                let source = sources[item.source - 1]
                return BriefingStory(
                    title: item.title.trimmingCharacters(in: .whitespacesAndNewlines),
                    body: item.body.trimmingCharacters(in: .whitespacesAndNewlines),
                    sourceTitle: source.title,
                    link: source.link,
                    published: source.published
                )
            }
            let new = Greeting(
                headline: reply.headline.trimmingCharacters(in: .whitespacesAndNewlines),
                message: reply.message.trimmingCharacters(in: .whitespacesAndNewlines),
                createdAt: .now,
                entryCount: entryCount,
                stories: stories
            )
            greeting = new
            memory.greeting = new
            memory.lastVisit = .now
            memory.lastPortfolioTotal = portfolio.snapshot?.total ?? memory.lastPortfolioTotal
            if let data = try? JSONEncoder().encode(memory) {
                defaults.set(data, forKey: Self.storageKey)
            }
        } catch {
            logger.error("Luna greeting failed: \(error)")
        }
    }

    // MARK: - Prompt

    private struct Reply: Decodable {
        struct Item: Decodable {
            let title: String
            let body: String
            let source: Int
        }
        let headline: String
        let message: String
        let briefing: [Item]
    }

    private static let schema = OpenAIClient.object([
        "headline": ["type": "string"],
        "message": ["type": "string"],
        "briefing": [
            "type": "array",
            "items": OpenAIClient.object([
                "title": ["type": "string"],
                "body": ["type": "string"],
                "source": ["type": "integer"],
            ]),
        ],
    ])

    private static let persona = """
    You are Luna, the voice of the Everything App, a personal dashboard. Each time the user \
    opens the app you write two things from the briefing you're given.

    1. The welcome at the top of the home screen (headline + message): set the scene for \
    the day and say what's moving in the markets, using the Financial Times headlines. \
    Personal data is only a light touch: at most one short aside, and only if it ties in \
    naturally, like their portfolio's move on a day the markets are moving.

    2. The markets briefing (briefing): pick the one or two stories that matter most for \
    markets and investors (rates and bonds, stocks, currencies, commodities, central banks, \
    major companies, or politics that moves markets). Prefer the Markets section. Retell each \
    one in your own words, like a sharp friend explaining it over coffee: what happened, and \
    why it matters for markets. You may explain background and mechanics in general terms \
    (what a bond sell-off does to borrowing costs, say), but the specifics of the story must \
    come from its headline and summary.

    Tone: warm, sharp, dryly funny, never breathless. Vary your style from visit to visit.

    Rules:
    - Never invent facts, numbers, names or quotes that aren't in the briefing. If the \
    headline and summary are thin, keep the retelling short rather than padding it.
    - headline: 2 to 5 words. It replaces "Good morning" as the screen's title. No emoji, no \
    trailing period.
    - message: 2 or 3 short sentences, at most about 260 characters.
    - briefing: 1 or 2 items (none if there are no headlines). title: your own short title, \
    3 to 8 words. body: 60 to 120 words, one or two short paragraphs separated by a blank \
    line. source: the number of the story you're retelling, from the NEWS list.
    - Plain text everywhere: no emoji, no markdown, no hashtags.
    - Don't address the user by name. Don't repeat or closely echo your previous greeting.
    - If there are no headlines, write a general welcome for the time of day instead.
    """
}

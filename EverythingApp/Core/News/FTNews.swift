import Foundation

nonisolated struct NewsStory: Codable, Hashable, Identifiable {
    var title: String
    var summary: String
    var link: URL?
    var published: Date?

    var id: String { link?.absoluteString ?? title }
}

/// Top stories from the Financial Times' public RSS feeds: the home page (editor-ranked)
/// and markets.
nonisolated enum FTNews {
    static let homeFeed = URL(string: "https://www.ft.com/rss/home")!
    static let marketsFeed = URL(string: "https://www.ft.com/markets?format=rss")!

    static func headlines(session: URLSession = .shared) async throws -> (top: [NewsStory], markets: [NewsStory]) {
        async let top = stories(from: homeFeed, session: session)
        async let markets = stories(from: marketsFeed, session: session)
        return try await (top, markets)
    }

    static func stories(from feed: URL, session: URLSession = .shared) async throws -> [NewsStory] {
        var request = URLRequest(url: feed)
        request.timeoutInterval = 15
        let (data, _) = try await session.data(for: request)
        return RSSParser.parse(data)
    }
}

/// Minimal RSS 2.0 reader: title, description, link and pubDate per <item>.
private nonisolated final class RSSParser: NSObject, XMLParserDelegate {
    private var stories: [NewsStory] = []
    private var current: [String: String]?
    private var text = ""

    static func parse(_ data: Data) -> [NewsStory] {
        let delegate = RSSParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.stories
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        if element == "item" { current = [:] }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        text += String(decoding: block, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        guard current != nil else { return }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch element {
        case "title", "description", "link", "pubDate":
            current?[element] = value
        case "item":
            if let item = current, let title = item["title"], !title.isEmpty {
                stories.append(NewsStory(
                    title: title,
                    summary: item["description"] ?? "",
                    link: item["link"].flatMap(URL.init(string:)),
                    published: item["pubDate"].flatMap(Self.dateFormatter.date(from:))
                ))
            }
            current = nil
        default:
            break
        }
        text = ""
    }
}

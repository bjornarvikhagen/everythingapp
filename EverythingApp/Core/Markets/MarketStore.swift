import Foundation
import Observation
import OSLog

nonisolated struct MarketQuote: Codable, Equatable, Identifiable {
    var symbol: String
    var label: String
    var price: Double
    var previousClose: Double
    var time: Date

    var id: String { symbol }
    /// Change since the previous close, as a fraction.
    var change: Double { previousClose > 0 ? price / previousClose - 1 : 0 }
}

/// Prices for the ticker tape, from Yahoo Finance's public chart endpoint (no key). The
/// last quotes are cached so the tape is filled instantly on launch.
@Observable
final class MarketStore {
    /// The ticker tape, in display order. Yahoo symbols.
    static let watchlist: [(symbol: String, label: String)] = [
        ("^SP500-45", "S&P 500 IT"),
        ("^NDX", "Nasdaq 100"),
        ("BTC-USD", "BTC"),
        ("SOL-USD", "SOL"),
        ("HYPE32196-USD", "HYPE"),
    ]

    private(set) var quotes: [MarketQuote]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private let logger = Logger(subsystem: "EverythingApp", category: "Markets")
    private static let storageKey = "markets.quotes.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        quotes = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode([MarketQuote].self, from: $0) } ?? []
    }

    /// Fixed quotes, no network. For previews.
    init(preview quotes: [MarketQuote]) {
        defaults = UserDefaults(suiteName: "previews") ?? .standard
        self.quotes = quotes
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let fetched = await withTaskGroup(of: MarketQuote?.self) { group in
            for item in Self.watchlist {
                group.addTask { try? await YahooChart.quote(symbol: item.symbol, label: item.label) }
            }
            var results: [MarketQuote] = []
            for await quote in group {
                if let quote { results.append(quote) }
            }
            return results
        }
        guard !fetched.isEmpty else {
            logger.error("No quotes fetched")
            return
        }

        // Keep the watchlist order; fall back to the cached quote for any symbol that failed.
        // Cached and fetched quotes share symbols; the fetched (later) one wins.
        let bySymbol = Dictionary((quotes + fetched).map { ($0.symbol, $0) }, uniquingKeysWith: { _, fresh in fresh })
        quotes = Self.watchlist.compactMap { bySymbol[$0.symbol] }
        if let data = try? JSONEncoder().encode(quotes) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}

/// Yahoo Finance's unofficial chart endpoint: `meta` has the live price and previous close.
private nonisolated enum YahooChart {
    private struct Response: Decodable {
        struct Chart: Decodable { let result: [Result]? }
        struct Result: Decodable { let meta: Meta }
        struct Meta: Decodable {
            let regularMarketPrice: Double?
            let chartPreviousClose: Double?
            let previousClose: Double?
            let regularMarketTime: TimeInterval?
        }
        let chart: Chart
    }

    private static let symbolCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._"))

    static func quote(symbol: String, label: String) async throws -> MarketQuote? {
        guard let encoded = symbol.addingPercentEncoding(withAllowedCharacters: symbolCharacters),
              let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?range=1d&interval=1d") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        // Yahoo rejects requests without a browser-like user agent.
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")

        let (data, _) = try await URLSession.shared.data(for: request)
        guard let meta = try JSONDecoder().decode(Response.self, from: data).chart.result?.first?.meta,
              let price = meta.regularMarketPrice,
              let previous = meta.chartPreviousClose ?? meta.previousClose else { return nil }
        return MarketQuote(
            symbol: symbol,
            label: label,
            price: price,
            previousClose: previous,
            time: meta.regularMarketTime.map(Date.init(timeIntervalSince1970:)) ?? .now
        )
    }
}

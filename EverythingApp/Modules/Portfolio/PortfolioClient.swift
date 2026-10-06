import Foundation

/// Everything the portfolio module shows, derived from pfmanager's `/api/state`.
/// Codable so the last snapshot can be cached and shown instantly on launch.
nonisolated struct PortfolioSnapshot: Codable {
    struct Point: Codable, Identifiable {
        var date: Date
        var value: Double
        var id: Date { date }
    }

    struct Holding: Codable, Identifiable {
        var id: Int
        var name: String
        /// "fund", "crypto" or "cash"
        var kind: String
        var account: String?
        var value: Double
        /// Change since the previous close, as a fraction. Nil for cash.
        var dayChange: Double?
    }

    var asOf: Date
    /// Fund prices are intraday estimates until the official NAV is published.
    var isEstimated: Bool
    var currency: String
    var fund: Double
    var crypto: Double
    var cash: Double
    var invested: Double?
    var previousClose: Double?
    /// Today's points, oldest first.
    var intraday: [Point]
    /// One point per day, oldest first; the last point is the live total.
    var daily: [Point]
    /// Largest first.
    var holdings: [Holding]

    var total: Double { fund + crypto + cash }
    var dayChange: Double { previousClose.map { total - $0 } ?? 0 }
    var dayChangeFraction: Double {
        guard let previousClose, previousClose > 0 else { return 0 }
        return dayChange / previousClose
    }
    var totalReturn: Double? { invested.map { total - $0 } }
}

/// Fetches the portfolio from pfmanager using HTTP basic auth.
nonisolated struct PortfolioClient {
    let baseURL: URL
    let username: String
    let password: String
    var session: URLSession = .shared

    /// Reads `PortfolioHost` / `PortfolioUser` / `PortfolioPassword` from Info.plist,
    /// filled in from `Config/Secrets.xcconfig`. Nil when not configured.
    static func fromBundle(_ bundle: Bundle = .main) -> PortfolioClient? {
        func value(_ key: String) -> String? {
            let string = (bundle.object(forInfoDictionaryKey: key) as? String)?.trimmingCharacters(in: .whitespaces)
            return string?.isEmpty == false ? string : nil
        }
        guard let host = value("PortfolioHost"),
              let username = value("PortfolioUser"),
              let password = value("PortfolioPassword"),
              let url = URL(string: "https://\(host)") else { return nil }
        return PortfolioClient(baseURL: url, username: username, password: password)
    }

    var host: String { baseURL.host() ?? baseURL.absoluteString }

    /// Runs off the main actor: the response is ~500 KB with ~1 200 dated rows.
    @concurrent
    func fetch() async throws -> PortfolioSnapshot {
        var request = URLRequest(url: baseURL.appending(path: "api/state"))
        // Generous: fly.dev machines can take a few seconds to wake up.
        request.timeoutInterval = 30
        let credentials = Data("\(username):\(password)".utf8).base64EncodedString()
        request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw PortfolioError.http(status)
        }
        return try JSONDecoder().decode(StateDTO.self, from: data).snapshot(now: .now)
    }
}

nonisolated enum PortfolioError: LocalizedError {
    case http(Int)
    case empty

    var errorDescription: String? {
        switch self {
        case .http(401), .http(403): "pfmanager rejected the login."
        case .http(let status): "pfmanager returned HTTP \(status)."
        case .empty: "pfmanager returned no portfolio data."
        }
    }
}

// MARK: - Wire format

private nonisolated struct StateDTO: Decodable {
    struct Totals: Decodable {
        let date: String
        let fund: Double
        let crypto: Double
        let cash: Double
        let invested: Double?
        let estimated: Bool?

        var total: Double { fund + crypto + cash }
    }

    struct HoldingDTO: Decodable {
        struct Price: Decodable { let price: Double? }

        let id: Int
        let name: String
        let kind: String
        let account: String?
        let units: Double?
        let price: Double?
        let prev: Price?
        let savedEstimate: Price?
    }

    struct Settings: Decodable { let currency: String? }

    let holdings: [HoldingDTO]
    let daily: [Totals]
    let intraday: [Totals]
    let settings: Settings?

    func snapshot(now: Date) throws -> PortfolioSnapshot {
        guard let latest = intraday.last ?? daily.last else { throw PortfolioError.empty }
        let asOf = Self.parseDate(latest.date) ?? now

        // `daily` is keyed by "yyyy-MM-dd"; today's row holds yesterday's official fund
        // prices, so the live total replaces it and the previous row is the close.
        let todayKey = Self.dayFormatter.string(from: now)
        let pastDays = daily.filter { $0.date < todayKey }
        let dailyPoints = pastDays.compactMap { row in
            Self.parseDate(row.date).map { PortfolioSnapshot.Point(date: $0, value: row.total) }
        } + [PortfolioSnapshot.Point(date: asOf, value: latest.total)]

        let holdings = holdings.compactMap { h -> PortfolioSnapshot.Holding? in
            let price = h.savedEstimate?.price ?? h.price ?? 0
            let value = (h.units ?? 0) * price
            guard value >= 1 else { return nil }  // sold-out positions
            var change: Double?
            if h.kind != "cash", let previous = h.prev?.price, previous > 0 {
                change = price / previous - 1
            }
            return PortfolioSnapshot.Holding(
                id: h.id, name: h.name, kind: h.kind, account: h.account,
                value: value, dayChange: change
            )
        }
        .sorted { $0.value > $1.value }

        return PortfolioSnapshot(
            asOf: asOf,
            isEstimated: latest.estimated ?? false,
            currency: settings?.currency ?? "NOK",
            fund: latest.fund,
            crypto: latest.crypto,
            cash: latest.cash,
            invested: latest.invested,
            previousClose: pastDays.last?.total,
            intraday: intraday.compactMap { row in
                Self.parseDate(row.date).map { PortfolioSnapshot.Point(date: $0, value: row.total) }
            },
            daily: dailyPoints,
            holdings: holdings
        )
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    // Formatters are expensive to create; parsing ~1 200 dates with fresh ones took ~0.5 s.
    private static let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let iso = ISO8601DateFormatter()

    /// Accepts plain days ("2026-10-05") and ISO 8601 timestamps, with or without
    /// fractional seconds.
    private static func parseDate(_ string: String) -> Date? {
        if string.count == 10 { return dayFormatter.date(from: string) }
        return isoFractional.date(from: string) ?? iso.date(from: string)
    }
}

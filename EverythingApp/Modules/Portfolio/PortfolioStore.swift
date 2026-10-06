import Foundation
import Observation
import OSLog

/// Holds the latest portfolio snapshot. The last good snapshot is cached on disk so the
/// card has a value immediately on launch, then `refresh()` fetches a fresh one.
@Observable
final class PortfolioStore {
    enum Status: Equatable {
        case notConfigured
        case idle
        case loading
        case failed(String)
    }

    private(set) var snapshot: PortfolioSnapshot?
    private(set) var status: Status

    @ObservationIgnored private let client: PortfolioClient?
    @ObservationIgnored private let cacheURL: URL?
    @ObservationIgnored private let logger = Logger(subsystem: "EverythingApp", category: "Portfolio")

    init(client: PortfolioClient? = .fromBundle()) {
        self.client = client
        status = client == nil ? .notConfigured : .idle
        cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "portfolio-snapshot.json")
        snapshot = cacheURL
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(PortfolioSnapshot.self, from: $0) }
    }

    /// Fixed data, no network. For previews.
    init(snapshot: PortfolioSnapshot) {
        client = nil
        cacheURL = nil
        status = .idle
        self.snapshot = snapshot
    }

    var sourceName: String? { client?.host }

    func refresh() async {
        guard let client, status != .loading else { return }
        status = .loading
        do {
            let fresh = try await client.fetch()
            snapshot = fresh
            status = .idle
            if let cacheURL {
                try? JSONEncoder().encode(fresh).write(to: cacheURL, options: .atomic)
            }
        } catch {
            logger.error("Portfolio refresh failed: \(error)")
            status = .failed(error.localizedDescription)
        }
    }
}

extension PortfolioSnapshot {
    /// Synthetic data for previews.
    static var sample: PortfolioSnapshot {
        let now = Date.now
        let daily = (0..<400).map { i -> Point in
            let t = Double(i)
            return Point(
                date: now.addingTimeInterval(-Double(399 - i) * 86_400),
                value: 820_000 + t * 600 + sin(t / 9) * 18_000 + sin(t / 37) * 30_000
            )
        }
        let intraday = (0..<24).map { i in
            Point(date: now.addingTimeInterval(-Double(23 - i) * 1_800), value: daily[daily.count - 2].value + Double(i) * 400 + sin(Double(i)) * 1_500)
        }
        return PortfolioSnapshot(
            asOf: now, isEstimated: true, currency: "NOK",
            fund: intraday.last!.value * 0.88, crypto: intraday.last!.value * 0.09, cash: intraday.last!.value * 0.03,
            invested: 650_000, previousClose: daily[daily.count - 2].value,
            intraday: intraday, daily: daily,
            holdings: [
                Holding(id: 1, name: "Global Index Fund", kind: "fund", account: "ASK", value: 612_400, cost: 480_000, dayChange: 0.0081),
                Holding(id: 2, name: "Tech Fund", kind: "fund", account: "IKZ", value: 184_250, cost: 160_000, dayChange: -0.0124),
                Holding(id: 3, name: "Bitcoin", kind: "crypto", account: nil, value: 86_100, cost: 50_000, dayChange: 0.0342),
                Holding(id: 4, name: "Cash", kind: "cash", account: nil, value: 28_000, cost: nil, dayChange: nil),
            ]
        )
    }
}

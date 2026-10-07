import Foundation
import Testing
@testable import EverythingApp

/// Serves canned responses for requests made through a test URLSession.
nonisolated final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var response: (status: Int, body: Data) = (200, Data())
    nonisolated(unsafe) static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        let http = HTTPURLResponse(url: request.url!, statusCode: Self.response.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.response.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Portfolio client", .serialized)
struct PortfolioClientTests {
    private var client: PortfolioClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return PortfolioClient(baseURL: URL(string: "https://pf.example")!, username: "me", password: "secret", session: URLSession(configuration: configuration))
    }

    /// A made-up /api/state response shaped like pfmanager's.
    private func stateJSON() throws -> Data {
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func dayKey(_ ago: Int) -> String { day.string(from: Calendar.current.date(byAdding: .day, value: -ago, to: .now)!) }

        let state: [String: Any] = [
            "holdings": [
                ["id": 1, "name": "Index fund", "kind": "fund", "account": "ASK", "units": 10, "price": 100, "prev": ["price": 95], "savedEstimate": ["price": 110]],
                ["id": 2, "name": "Sold out", "kind": "fund", "units": 0, "price": 50],
                ["id": 3, "name": "Cash", "kind": "cash", "units": 1, "price": 500, "prev": ["price": 500]],
            ],
            "daily": [
                ["date": dayKey(2), "fund": 900, "crypto": 0, "cash": 500],
                ["date": dayKey(1), "fund": 950, "crypto": 0, "cash": 500, "invested": 1000],
                ["date": dayKey(0), "fund": 950, "crypto": 0, "cash": 500],
            ],
            "intraday": [
                ["date": iso.string(from: .now.addingTimeInterval(-3600)), "fund": 1000, "crypto": 0, "cash": 500, "invested": 1000],
                ["date": iso.string(from: .now), "fund": 1100, "crypto": 0, "cash": 500, "invested": 1000, "estimated": true],
            ],
            "settings": ["currency": "NOK"],
            "activity": [],  // ignored fields are fine
        ]
        return try JSONSerialization.data(withJSONObject: state)
    }

    @Test func parsesTotalsChangeAndHoldings() async throws {
        StubURLProtocol.response = (200, try stateJSON())
        let snapshot = try await client.fetch()

        #expect(snapshot.total == 1600)
        #expect(snapshot.previousClose == 1450)  // yesterday's row; today's row holds stale prices
        #expect(snapshot.dayChange == 150)
        #expect(snapshot.isEstimated)
        #expect(snapshot.invested == 1000)
        #expect(snapshot.intraday.count == 2)
        #expect(snapshot.daily.count == 3)  // two past days + the live total
        #expect(snapshot.holdings.map(\.name) == ["Index fund", "Cash"])  // sold-out dropped, largest first
        #expect(snapshot.holdings.first?.value == 1100)  // live estimate price
        #expect(approximately(try #require(snapshot.holdings.first?.dayChange), 110.0 / 95 - 1))
        #expect(snapshot.holdings.last?.dayChange == nil)  // cash doesn't move
    }

    @Test func sendsBasicAuth() async throws {
        StubURLProtocol.response = (200, try stateJSON())
        _ = try await client.fetch()
        let header = StubURLProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization")
        #expect(header == "Basic " + Data("me:secret".utf8).base64EncodedString())
    }

    @Test func rejectedLoginIsReadable() async throws {
        StubURLProtocol.response = (401, Data())
        await #expect(throws: PortfolioError.self) { try await client.fetch() }
        #expect(PortfolioError.http(401).errorDescription == "pfmanager rejected the login.")
    }
}

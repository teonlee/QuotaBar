import Quotas
import Foundation
import Mockable
import Testing
@testable import DataSources
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@Suite
struct HTTPFetcherTests {

    private static let now = Date(timeIntervalSince1970: 1_700_000_000)

    // MARK: - Retry-After

    @Test
    func `should wait the seconds the server asks before trying again`() {
        #expect(HTTPFetcher.retryAfter("120", now: Self.now) == 120)
        #expect(HTTPFetcher.retryAfter("1", now: Self.now) == 1)
    }

    @Test
    func `should not trust a server asking to wait zero seconds (anthropics/claude-code#30930)`() {
        // /api/oauth/usage has been observed returning Retry-After: 0 while
        // still 429ing (anthropics/claude-code#30930). Treat 0 as no usable
        // value so the caller applies its fallback window instead.
        #expect(HTTPFetcher.retryAfter("0", now: Self.now) == nil)
    }

    @Test
    func `should wait until the future date the server gives before trying again`() {
        // 2023-11-14 22:13:20 UTC + 60s = 2023-11-14 22:14:20 UTC
        #expect(HTTPFetcher.retryAfter("Tue, 14 Nov 2023 22:14:20 GMT", now: Self.now) == 60)
    }

    @Test
    func `should not trust a try-again date in the past`() {
        #expect(HTTPFetcher.retryAfter("Tue, 14 Nov 2023 22:00:00 GMT", now: Self.now) == nil)
    }

    @Test
    func `should not trust a try-again time that is missing, blank, negative or not a number`() {
        #expect(HTTPFetcher.retryAfter(nil, now: Self.now) == nil)
        #expect(HTTPFetcher.retryAfter("", now: Self.now) == nil)
        #expect(HTTPFetcher.retryAfter("   ", now: Self.now) == nil)
        #expect(HTTPFetcher.retryAfter("not a number", now: Self.now) == nil)
        #expect(HTTPFetcher.retryAfter("-5", now: Self.now) == nil)
    }

    // MARK: - 429

    private func fetch429(_ headers: [String: String]) async -> Error? {
        let network = MockNetworkClient()
        let response = HTTPURLResponse(url: URL(string: "https://example.com")!, statusCode: 429, httpVersion: nil, headerFields: headers)!
        given(network).request(.any).willReturn((Data(), response))
        let fetcher = HTTPFetcher(request: HTTPRequest(url: "https://example.com"), network: network, zone: Zones.seoul,
                                  now: { Self.now })
        do {
            _ = try await fetcher.fetch(with: nil)
            return nil
        } catch {
            return error
        }
    }

    @Test
    func `should be rate limited for as long as the server says when it answers 429`() async {
        let error = await fetch429(["Retry-After": "120"]) as? HTTPStatusError

        #expect(error?.status == 429)
        #expect(error?.reason == .rateLimited(retryAt: Self.now.addingTimeInterval(120)))
    }

    @Test
    func `should wait five minutes when the server answers 429 without a usable try-again time`() async {
        let missing = await fetch429([:]) as? HTTPStatusError
        let zero = await fetch429(["Retry-After": "0"]) as? HTTPStatusError

        #expect(missing?.reason == .rateLimited(retryAt: Self.now.addingTimeInterval(300)))
        #expect(zero?.reason == .rateLimited(retryAt: Self.now.addingTimeInterval(300)))
    }

    // MARK: - Filling a URL

    @Test
    func `should send a value with spaces and ampersands in a URL intact`() async throws {
        let network = MockNetworkClient()
        let seen = URLBox()
        given(network).request(.any).willProduce { request in
            seen.url = request.url
            return (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let fetcher = HTTPFetcher(request: HTTPRequest(url: "https://acme.test/usage?org={{org}}"), network: network,
                                  zone: Zones.seoul, now: { Self.now })

        _ = try await fetcher.fetch(with: Credential(["org": "team & org"]))

        let items = URLComponents(url: try #require(seen.url), resolvingAgainstBaseURL: false)?.queryItems
        #expect(items == [URLQueryItem(name: "org", value: "team & org")])
    }

    // MARK: - Dropped requests

    /// Fails the first `failures` requests with `error`, then answers 200.
    private final class FlakyNetwork: NetworkClient, @unchecked Sendable {
        let error: URLError
        var failures: Int
        var calls = 0
        init(_ code: URLError.Code, failures: Int) { error = URLError(code); self.failures = failures }
        func request(_ request: URLRequest) async throws -> (Data, URLResponse) {
            calls += 1
            if calls <= failures { throw error }
            return (Data("{}".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    private func fetcher(_ network: FlakyNetwork, method: String = "GET") -> HTTPFetcher {
        HTTPFetcher(request: HTTPRequest(url: "https://example.com", method: method), network: network, zone: Zones.seoul,
                    now: { Self.now })
    }

    @Test
    func `should ask once more when a read times out`() async throws {
        let network = FlakyNetwork(.timedOut, failures: 1)

        let response = try await fetcher(network).fetch(with: nil)

        #expect(response.status == 200)
        #expect(network.calls == 2)
    }

    @Test
    func `should give up after the second time out`() async {
        let network = FlakyNetwork(.timedOut, failures: 2)

        await #expect(throws: UsageError.self) { try await fetcher(network).fetch(with: nil) }
        #expect(network.calls == 2)
    }

    @Test
    func `should never send a write twice`() async {
        let network = FlakyNetwork(.timedOut, failures: 1)

        await #expect(throws: UsageError.self) { try await fetcher(network, method: "POST").fetch(with: nil) }
        #expect(network.calls == 1)
    }

    @Test
    func `should not ask again when the Mac is offline`() async {
        let network = FlakyNetwork(.notConnectedToInternet, failures: 1)

        await #expect(throws: UsageError.self) { try await fetcher(network).fetch(with: nil) }
        #expect(network.calls == 1)
    }
}

private final class URLBox: @unchecked Sendable {
    var url: URL?
}

import Foundation
import Quotas
import Mockable
import Synchronization
import Testing
@testable import DataSources
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@Suite
struct SessionKeepaliveTests {
    private final class Fixture: Sendable {
        let folder: URL
        var file: URL { folder.appendingPathComponent("session.json") }
        let now = Mutex(Date(timeIntervalSince1970: 1_700_000_000))
        let requests = Mutex(0)

        init() throws {
            folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        func store(access: String = "original-access", renewal: String = "original-renewal", expiry: Int) throws {
            let document = ["access": access, "renewal": renewal, "expiry": expiry, "ownerData": ["unchanged"]] as [String: Any]
            try JSONSerialization.data(withJSONObject: document).write(to: file, options: .atomic)
        }

        func source(
            status: Int = 200, headers: [String: String] = [:], keychain: (any KeychainItems)? = nil,
            duringRequest: @escaping @Sendable () async throws -> Void = {}
        ) throws -> DataSource {
            let lookup = keychain == nil
                ? #""jsonFile":{"path":"~/session.json","token":"$.access","refreshToken":"$.renewal","expiresAt":"$.expiry"}"#
                : #""keychain":{"service":"fixture","account":"work","token":"$.access","refreshToken":"$.renewal","expiresAt":"$.expiry"}"#
            let definition = try JSONDecoder().decode(DataSourceDefinition.self, from: Data("""
            {"kind":"usage","credential":{
                \(lookup),
                "refresh":{"oauth2":{"tokenURL":"https://example.test/renew","clientId":"fixture",
                    "keepalive":true,"onStatus":[401],"dueWhen":{"skew":300}}}},
             "fetch":{"http":{"url":"https://example.test/usage"}},
             "mapping":{"json":{"quotas":[{"kind":"weekly","usedPercent":"used"}]}}}
            """.utf8))
            let network = StubNetwork { request in
                let isRenewal = request.url?.path == "/renew"
                if isRenewal {
                    self.requests.withLock { $0 += 1 }
                    try await duringRequest()
                }
                let body = isRenewal
                    ? #"{"access_token":"next-access","refresh_token":"next-renewal","expires_in":3600}"#
                    : #"{"used":40}"#
                return (Data(body.utf8), HTTPURLResponse(
                    url: request.url!, statusCode: isRenewal ? status : 200, httpVersion: nil, headerFields: headers
                )!)
            }
            return DataSources.make(
                definition, providerId: "sample", cliExecutor: MockCLIExecutor(), network: network,
                makeTransport: { _, _, _, _ in MockRPCTransport() }, keychain: keychain, environment: { _ in nil },
                homeDirectory: folder, now: { self.now.withLock { $0 } }
            )
        }
    }

    private struct StubNetwork: NetworkClient {
        let respond: @Sendable (URLRequest) async throws -> (Data, URLResponse)

        func request(_ request: URLRequest) async throws -> (Data, URLResponse) {
            try await respond(request)
        }
    }

    private final class KeychainFixture: KeychainItems, Sendable {
        private struct Item {
            var value = #"{"access":"old","renewal":"original","expiry":1699999900,"companion":"keep"}"#
            var reads = 0
        }

        private let item = Mutex(Item())
        let rotates: Bool

        init(rotates: Bool = false) { self.rotates = rotates }

        func password(service: String, account: String?) -> String? { nil }
        func save(_ password: String, service: String, account: String?) -> Bool { false }

        func unattendedPassword(service: String, account: String?) -> String? {
            guard service == "fixture", account == "work" else { return nil }
            return item.withLock {
                $0.reads += 1
                if rotates, $0.reads == 2 {
                    $0.value = #"{"access":"cli","renewal":"cli","expiry":1699999900,"companion":"keep"}"#
                }
                return $0.value
            }
        }

        func replaceUnattendedPassword(_ password: String, matching expected: String, service: String, account: String?) -> Bool {
            guard service == "fixture", account == "work" else { return false }
            return item.withLock {
                guard $0.value == expected else { return false }
                $0.value = password
                return true
            }
        }

        var stored: String { item.withLock { $0.value } }
    }

    @Test
    func `should check and replace the same accessible Keychain item without an interactive read`() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let keychain = KeychainFixture()
        let source = try fixture.source(keychain: keychain)

        try await source.renewSessionIfDue()

        let fields = try #require(JSONSerialization.jsonObject(with: Data(keychain.stored.utf8)) as? [String: Any])
        #expect(fields["access"] as? String == "next-access")
        #expect(fields["companion"] as? String == "keep")
        #expect(fixture.requests.withLock { $0 } == 1)
    }

    @Test
    func `should skip a renewal when the CLI rotates just before the request`() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        let keychain = KeychainFixture(rotates: true)
        let source = try fixture.source(keychain: keychain)

        try await source.renewSessionIfDue()

        let fields = try #require(JSONSerialization.jsonObject(with: Data(keychain.stored.utf8)) as? [String: Any])
        #expect(fields["access"] as? String == "cli")
        #expect(fixture.requests.withLock { $0 } == 0)
    }

    @Test
    func `should renew a due credential in its configured store and leave unrelated fields intact`() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        try fixture.store(expiry: 1_700_000_301)
        let source = try fixture.source()

        try await source.renewSessionIfDue()
        #expect(fixture.requests.withLock { $0 } == 0)

        fixture.now.withLock { $0 += 1 }
        try await source.renewSessionIfDue()
        try await source.renewSessionIfDue()
        let fields = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: fixture.file)) as? [String: Any])

        #expect(fixture.requests.withLock { $0 } == 1)
        #expect(fields["access"] as? String == "next-access")
        #expect(fields["ownerData"] as? [String] == ["unchanged"])
    }

    @Test
    func `should leave the saved credential untouched and back off after a refresh fails`() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        try fixture.store(expiry: 1_699_999_900)
        let original = try Data(contentsOf: fixture.file)
        let source = try fixture.source(status: 429, headers: ["Retry-After": "7200"])

        await #expect(throws: DataSourceError.self) { try await source.renewSessionIfDue() }
        fixture.now.withLock { $0 += 3_600 }
        try await source.renewSessionIfDue()
        #expect(fixture.requests.withLock { $0 } == 1)
        #expect(try Data(contentsOf: fixture.file) == original)

        fixture.now.withLock { $0 += 3_601 }
        await #expect(throws: DataSourceError.self) { try await source.renewSessionIfDue() }
        #expect(fixture.requests.withLock { $0 } == 2)
        #expect(try Data(contentsOf: fixture.file) == original)
    }

    @Test
    func `should keep a CLI rotation that lands during renewal`() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        try fixture.store(expiry: 1_699_999_900)
        let source = try fixture.source {
            try fixture.store(access: "cli-access", renewal: "cli-renewal", expiry: 1_700_001_000)
        }

        try await source.renewSessionIfDue()

        let fields = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: fixture.file)) as? [String: Any])
        #expect(fields["access"] as? String == "cli-access")
        #expect(fields["renewal"] as? String == "cli-renewal")
        #expect(fixture.requests.withLock { $0 } == 1)
    }

    @Test
    func `should share one renewal between keepalive and a simultaneous usage probe`() async throws {
        let fixture = try Fixture()
        defer { try? FileManager.default.removeItem(at: fixture.folder) }
        try fixture.store(expiry: 1_699_999_900)
        let source = try fixture.source { try await Task.sleep(for: .milliseconds(100)) }

        async let renewal: Void = source.renewSessionIfDue()
        async let usage = source.fetchUsage()
        let snapshot = try await usage
        try await renewal

        #expect(fixture.requests.withLock { $0 } == 1)
        #expect(snapshot.quota(for: .weekly)?.percentRemaining == 60)
    }
}

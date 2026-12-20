import DataSources
import Foundation
import Mockable
import Providers
import Quotas
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A Claude login's API credit read from ay-gateway's
/// /v1/claude/credits by `claude-console-credits.js`: the Console's own
/// figures, nothing estimated, nothing for a login with no Console account.
@MainActor @Suite
struct ClaudeConsoleCreditsTests {
    static let gateway = #"""
    {"object":"list","data":[{"name":"work","organizations":[{"uuid":"org-1","balance":"211.51","currency":"USD",
      "plan_credits":[{"name":"API credit (Ultra)","program":"subscription_api_credit","currency":"USD","remaining":"198.91",
        "granted":"200.00","granted_at":"2026-11-24T17:02:06Z","expires_at":"2026-12-18T00:00:00Z","applies_to":["api"]}],
      "purchased_credits":[{"program":"api_credits","currency":"USD","remaining":"12.58","granted":"50.00"}]}]}]}
    """#

    final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var request: URLRequest?
        func record(_ request: URLRequest) { lock.lock(); self.request = request; lock.unlock() }
        var last: URLRequest? { lock.lock(); defer { lock.unlock() }; return request }
    }

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("console-credits-\(UUID().uuidString)", isDirectory: true)

    private func credits(account: String?, body: String = Self.gateway, status: Int = 200, seen: Seen = Seen()) throws -> DataSource {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let keyFile = folder.appendingPathComponent("gateway.json")
        try Data(#"{"api_key":"gateway-key"}"#.utf8).write(to: keyFile)
        let definition = try ProviderFactory.builtIn("claude")
        let network = MockNetworkClient()
        given(network).request(.any).willProduce { @Sendable request in
            seen.record(request)
            return (Data(body.utf8), StubbedProvider.response(status))
        }
        let settings = InMemoryProviderSettings()
        settings.setValue(keyFile.path, "gatewayKeyFile", forProvider: "claude")
        if let account { settings.setValue(account, "consoleAccount", forProvider: "claude") }
        let claude = Provider(definition: definition, settings: settings, makeDataSource: { source, login in
            DataSources.make(source, providerId: definition.id, cliExecutor: MockCLIExecutor(), network: network,
                             makeTransport: { _, _, _, _ in MockRPCTransport() }, scripts: ProviderFactory.builtInScripts,
                             secrets: MemoryVault().scoped(to: login), environment: { _ in nil },
                             homeDirectory: FileManager.default.temporaryDirectory, now: { Date() })
        }, vault: MemoryVault())
        return try #require(claude.dataSources(for: claude.defaultAccount).first { $0.kind == "apiCredits" })
    }

    @Test
    func `should show the Console's own credit left, granted and expiry for the login's account`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let seen = Seen()

        let usage = try await credits(account: "work", seen: seen).fetchUsage()

        #expect(seen.last?.url?.absoluteString == "http://127.0.0.1:8317/v1/claude/credits?account=work")
        #expect(seen.last?.value(forHTTPHeaderField: "Authorization") == "Bearer gateway-key")
        let quota = try #require(usage.quotas.first)
        #expect(usage.quotas.count == 1)
        #expect(quota.left == .money(Money(Decimal(string: "198.91")!, currency: "USD"), of: Money(200, currency: "USD")))
        #expect(quota.resetsAt == ISO8601DateFormatter().date(from: "2026-12-18T00:00:00Z"))
        #expect(quota.resetText == "API credit $198.91 of $200.00 · purchased $12.58")
    }

    @Test
    func `should show nothing when the gateway has no such Console account`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }

        let usage = try await credits(account: "home").fetchUsage()

        #expect(usage.quotas.isEmpty)
    }

    @Test
    func `should show nothing while the organization has no plan credit yet`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let body = #"{"data":[{"name":"work","organizations":[{"uuid":"org-1","balance":"0.00","plan_credits":[],"purchased_credits":[]}]}]}"#

        let usage = try await credits(account: "work", body: body).fetchUsage()

        #expect(usage.quotas.isEmpty)
    }

    @Test
    func `should say why when the gateway can't read the Console`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let body = #"{"data":[{"name":"work","organizations":[],"error":"console session refused (HTTP 403): sign in again and update the cookie"}]}"#

        await #expect(throws: (any Error).self) { try await credits(account: "work", body: body).fetchUsage() }
    }
}

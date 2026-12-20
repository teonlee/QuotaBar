import CryptoKit
import DataSources
import Foundation
import Mockable
import Providers
import Quotas
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A Claude login's plan usage read through ay-gateway's /v1/claude/usage,
/// with the gateway's own login: AyBar keeps no Claude token to renew, and
/// its own login is only the fallback.
@MainActor @Suite
struct ClaudeGatewayUsageTests {
    static let gatewayAuth = "claude-0000-work.json"
    static let answer = #"""
    {"five_hour":{"utilization":12.0,"resets_at":"2026-12-17T23:00:00Z"},
     "seven_day":{"utilization":18.0,"resets_at":"2026-12-20T08:00:00Z"},
     "profile":{"organization_type":"claude_max","rate_limit_tier":"default_claude_max_20x"}}
    """#

    final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var request: URLRequest?
        func record(_ request: URLRequest) { lock.lock(); self.request = request; lock.unlock() }
        var last: URLRequest? { lock.lock(); defer { lock.unlock() }; return request }
    }

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gateway-usage-\(UUID().uuidString)", isDirectory: true)

    private static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func gatewaySource(body: String = Self.answer, seen: Seen = Seen()) throws -> DataSource {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let keyFile = folder.appendingPathComponent("gateway.json")
        try Data(#"{"api_key":"gateway-key"}"#.utf8).write(to: keyFile)
        let definition = try ProviderFactory.builtIn("claude")
        let network = MockNetworkClient()
        given(network).request(.any).willProduce { @Sendable request in
            seen.record(request)
            return (Data(body.utf8), StubbedProvider.response(200))
        }
        let settings = InMemoryProviderSettings()
        settings.setValue(keyFile.path, "gatewayKeyFile", forProvider: "claude")
        settings.setValue(Self.gatewayAuth, "gatewayAuth", forProvider: "claude")
        let claude = Provider(definition: definition, settings: settings, makeDataSource: { source, login in
            DataSources.make(source, providerId: definition.id, cliExecutor: MockCLIExecutor(), network: network,
                             makeTransport: { _, _, _, _ in MockRPCTransport() }, scripts: ProviderFactory.builtInScripts,
                             secrets: MemoryVault().scoped(to: login), environment: { _ in nil },
                             homeDirectory: FileManager.default.temporaryDirectory, now: { Date() })
        }, vault: MemoryVault())
        return try #require(claude.dataSources(for: claude.defaultAccount).first { $0.kind == "gateway" })
    }

    @Test
    func `should read the plan usage through the gateway naming the login by its hashed auth id`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let seen = Seen()

        let usage = try await gatewaySource(seen: seen).fetchUsage()

        #expect(seen.last?.url?.absoluteString == "http://127.0.0.1:8317/v1/claude/usage?auth=\(Self.sha256(Self.gatewayAuth))")
        #expect(seen.last?.value(forHTTPHeaderField: "Authorization") == "Bearer gateway-key")
        #expect(usage.sessionQuota?.percentRemaining == 88)
        #expect(usage.weeklyQuota?.percentRemaining == 82)
    }

    @Test
    func `should read the plan from the profile the gateway adds`() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }

        let usage = try await gatewaySource().fetchUsage()

        #expect(usage.accountTier == .custom("ULTRA"))
    }

    @Test
    func `should read an added login through the gateway with this Mac's gateway key, falling back to its own login`() throws {
        let sources = try ProviderFactory.builtIn("claude").dataSources(forAccount: [
            "folder": "/Users/me/claude-work", "accountId": "work@example.com", "gatewayAuth": Self.gatewayAuth,
        ])

        let gateway = try #require(sources.first { $0.kind == "gateway" })
        guard case .http(let request) = gateway.fetch else { Issue.record("gateway is not a web request"); return }
        #expect(request.url.hasSuffix("/v1/claude/usage?auth=\(Self.sha256(Self.gatewayAuth))"))
        #expect(gateway.credential?.lookupOrder == ["{{setting.gatewayKeyFile}}"])
        #expect(gateway.fallback?.to == "api")
        #expect(sources.contains { $0.kind == "api" })
    }

    @Test
    func `should leave the gateway out for a login the gateway doesn't hold, keeping its own`() throws {
        let sources = try ProviderFactory.builtIn("claude").dataSources(forAccount: [
            "folder": "/Users/me/claude-work", "accountId": "work@example.com",
        ])

        #expect(!sources.contains { $0.kind == "gateway" })
        #expect(sources.contains { $0.kind == "api" })
    }
}

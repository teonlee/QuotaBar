import DataSources
import Foundation
import Mockable
import Providers
import Synchronization
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@MainActor
@Suite
struct ConfiguredSessionKeepaliveTests {
    private final class RenewalNetwork: NetworkClient, Sendable {
        let calls = Mutex<[String]>([])

        func request(_ request: URLRequest) async throws -> (Data, URLResponse) {
            let form = request.httpBody.map { String(decoding: $0, as: UTF8.self) } ?? ""
            let account = ["plain", "personal", "work"].first { form.contains("fixture-\($0)") } ?? "unexpected"
            calls.withLock { $0.append(account) }
            let status = account == "personal" ? 500 : 200
            return (Data(#"{"access_token":"renewed"}"#.utf8),
                    HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    @Test
    func `should renew the plain and every added login even when the product and an account are paused`() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folders = ["plain", "personal", "work"].map { root.appendingPathComponent($0) }
        defer { try? FileManager.default.removeItem(at: root) }
        for folder in folders {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let credential = ["access": "old", "renewal": "fixture-\(folder.lastPathComponent)", "who": folder.lastPathComponent]
            try JSONSerialization.data(withJSONObject: credential).write(to: folder.appendingPathComponent("session.json"))
        }

        let credentialSource = try JSONDecoder().decode(DataSourceDefinition.self, from: Data("""
        {"kind":"credential","credential":{
          "jsonFile":{"path":"{{account.folder}}/session.json","token":"$.access","refreshToken":"$.renewal","refreshedAt":"$.refreshed"},
          "refresh":{"oauth2":{"tokenURL":"https://example.test/renew","clientId":"sample","every":691200,"keepalive":true}}},
         "fetch":{"http":{"url":"https://example.test/usage"}},"mapping":{"json":{"quotas":[]}}}
        """.utf8))
        let usageSource = try JSONDecoder().decode(DataSourceDefinition.self, from: Data("""
        {"kind":"usage","fetch":{"http":{"url":"https://example.test/usage"}},"mapping":{"json":{"quotas":[]}}}
        """.utf8))
        let definition = ProviderDefinition(
            profile: ProviderProfile(id: "example", name: "Example"),
            dataSources: [usageSource, credentialSource], defaultDataSource: "usage",
            accounts: .init(folder: .init(
                default: folders[0].path,
                signedInAs: SignedInAs(file: "{{account.folder}}/session.json", fields: ["id": "$.who"])
            ))
        )
        let network = RenewalNetwork()
        let settings = InMemoryProviderSettings()
        let provider = Provider(
            definition: definition, settings: settings,
            accounts: folders.dropFirst().map { folder in
                ProviderAccountConfig(accountId: folder.lastPathComponent, label: "",
                                      probeConfig: ["folder": folder.path, "accountId": folder.lastPathComponent])
            },
            makeDataSource: { definition, login in
                DataSources.make(
                    definition, providerId: login, cliExecutor: MockCLIExecutor(), network: network,
                    makeTransport: { _, _, _, _ in MockRPCTransport() },
                    environment: { _ in nil }, homeDirectory: root, now: { Date() }
                )
            }
        )
        provider.isEnabled = false
        let personal = try #require(provider.accounts.first { $0.accountId == "personal" })
        personal.pause()
        let providers = Providers([provider], make: { _ in provider })

        await SessionKeepalive(providers: providers).check()

        #expect(providers.lineup.isEmpty)
        #expect(network.calls.withLock { $0 } == ["plain", "personal", "work"])
        let untouchedUsage = provider.accounts.allSatisfy { $0.snapshot == nil && $0.lastError == nil }
        #expect(untouchedUsage)
        for folder in folders {
            let data = try Data(contentsOf: folder.appendingPathComponent("session.json"))
            let saved = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])
            #expect(saved["access"] == (folder.lastPathComponent == "personal" ? "old" : "renewed"))
        }
    }
}

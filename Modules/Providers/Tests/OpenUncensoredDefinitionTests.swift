import DataSources
import Foundation
import Mockable
import Providers
import Quotas
import Testing

/// OpenUncensored as data: the prepaid credit left, read from `/v1/credits`,
/// is money with no ceiling; the key comes from an environment variable, a key
/// file or a saved key, and an added account only ever uses its own saved key.
@MainActor @Suite
struct OpenUncensoredDefinitionTests {
    static let credits = #"{"object":"credits","data":{"remaining_usd":9.95,"balance_usd":9.97,"pending_usage_usd":0.02,"currency":"usd","top_up_url":"https://openuncensored.com/credits"}}"#

    private func make(body: String = credits, status: Int = 200, environment: [String: String] = [:],
                      vault: MemoryVault = MemoryVault(["openuncensored.apiKey": "personal"]),
                      settings: InMemoryProviderSettings = InMemoryProviderSettings(), replies: [String: String]? = nil) throws -> Provider {
        let definition = try ProviderFactory.builtIn("openuncensored")
        let network = MockNetworkClient()
        given(network).request(.any).willProduce { @Sendable request in
            guard request.httpMethod == "GET", request.url?.absoluteString == "https://api.openuncensored.com/v1/credits",
                  request.value(forHTTPHeaderField: "Accept") == "application/json" else { return (Data(), StubbedProvider.response(400)) }
            if let replies {
                guard let response = replies[request.value(forHTTPHeaderField: "Authorization") ?? ""] else {
                    return (Data(), StubbedProvider.response(401))
                }
                return (Data(response.utf8), StubbedProvider.response(200))
            }
            return (Data(body.utf8), StubbedProvider.response(status))
        }
        return Provider(definition: definition, settings: settings, accounts: settings.accounts(forProvider: definition.id),
                        makeDataSource: { source, login in
            DataSources.make(source, providerId: definition.id, cliExecutor: MockCLIExecutor(), network: network,
                             makeTransport: { _, _, _, _ in MockRPCTransport() }, secrets: vault.scoped(to: login),
                             environment: { environment[$0] }, homeDirectory: FileManager.default.temporaryDirectory, now: { Date() })
        }, vault: vault)
    }

    private func credits(remaining: String) -> String {
        "{\"object\":\"credits\",\"data\":{\"remaining_usd\":\(remaining),\"balance_usd\":\(remaining),\"pending_usage_usd\":0}}"
    }

    @Test func `should read OpenUncensored from its credits API by default`() throws {
        let provider = try make()
        #expect(provider.definition.dataSources.map(\.kind) == ["api"])
        #expect(provider.definition.defaultDataSource == "api")
    }

    @Test func `should show OpenUncensored with its credits page, off until turned on, sending its key only to the OpenUncensored API`() throws {
        let provider = try make()
        #expect(provider.id == "openuncensored")
        #expect(provider.name == "OpenUncensored")
        #expect(!provider.plainIsInLineup)
        #expect(provider.definition.profile.links.dashboard == URL(string: "https://openuncensored.com/credits"))
        #expect(provider.definition.keyDestinations == ["api.openuncensored.com"])
    }

    @Test func `should show the credit left in dollars, with no ceiling, no percentage and no window`() async throws {
        let quota = try #require(try await make().refreshPlain().quotas.first)
        #expect(quota.quotaType == .modelSpecific("Credits"))
        #expect(quota.left == .money(Money(Decimal(string: "9.95")!, currency: "USD"), of: nil))
        #expect(quota.percentLeft == nil)
        #expect(quota.window == nil)
    }

    @Test func `should show the balance and the usage not yet charged next to the credit left`() async throws {
        let usage = try await make().refreshPlain()
        #expect(usage.extensionMetrics == [ExtensionMetric(label: "Balance", value: "9.97", unit: "USD"),
                                           ExtensionMetric(label: "Pending usage", value: "0.02", unit: "USD")])
    }

    @Test(arguments: ["95.5", "0", "1245.67", "0.12345678"])
    func `should read the credit left as exact dollars`(_ amount: String) async throws {
        let quota = try #require(try await make(body: credits(remaining: amount)).refreshPlain().quotas.first)
        #expect(quota.left == .money(Money(Decimal(string: amount)!, currency: "USD"), of: nil))
    }

    @Test(arguments: ["not JSON", "{}", #"{"data":{}}"#, #"{"data":{"balance_usd":5}}"#, #"{"data":{"remaining_usd":"abc"}}"#,
                      #"{"data":{"remaining_usd":null}}"#, #"{"error":{"message":"x"}}"#])
    func `should fail at reading the answer when OpenUncensored reports no readable credit`(_ body: String) async throws {
        let product = try make(body: body)
        let account = product.defaultAccount
        await #expect(throws: UsageError.self) { try await product.refresh(account) }
        #expect(account.lastFailedStep == .mapping)
    }

    @Test func `should say the key is missing when there is none`() async throws {
        let product = try make(vault: MemoryVault())
        let account = product.defaultAccount
        #expect(await product.isAvailable(account) == false)
        await #expect(throws: UsageError.authenticationRequired) { try await product.refresh(account) }
        #expect(account.lastFailedStep == .lookup)
    }

    @Test(arguments: [401, 403]) func `should ask to sign in again when OpenUncensored refuses the key`(_ status: Int) async throws {
        await #expect(throws: UsageError.authenticationRequired) { try await make(status: status).refreshPlain() }
    }

    @Test(arguments: [429, 500]) func `should fail at fetching when OpenUncensored is rate-limiting or down`(_ status: Int) async throws {
        let product = try make(status: status)
        let account = product.defaultAccount
        await #expect(throws: UsageError.self) { try await product.refresh(account) }
        #expect(account.lastFailedStep == .fetch)
    }

    @Test func `should use the environment key before the key file and the saved key`() async throws {
        let provider = try make(environment: ["OPENUNCENSORED_API_KEY": "environment"],
                                replies: ["Bearer environment": credits(remaining: "40"), "Bearer personal": credits(remaining: "1")])
        #expect(try await provider.refreshPlain().quotas.first?.dollarRemaining == 40)
    }

    @Test func `should use the key from the environment variable the person named`() async throws {
        let settings = InMemoryProviderSettings()
        settings.setValue("MY_OU_KEY", "authEnvVar", forProvider: "openuncensored")
        let provider = try make(environment: ["MY_OU_KEY": "named"], vault: MemoryVault(), settings: settings,
                                replies: ["Bearer named": credits(remaining: "3")])
        #expect(try await provider.refreshPlain().quotas.first?.dollarRemaining == 3)
    }

    @Test func `should read the key from the key file at its api_key before the saved key`() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ou-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let keyFile = folder.appendingPathComponent("openuncensored.json")
        try Data(#"{"api_key":"from-file"}"#.utf8).write(to: keyFile)
        let settings = InMemoryProviderSettings()
        settings.setValue(keyFile.path, "keyFile", forProvider: "openuncensored")
        let provider = try make(settings: settings, replies: ["Bearer from-file": credits(remaining: "7"), "Bearer personal": credits(remaining: "1")])

        #expect(try await provider.refreshPlain().quotas.first?.dollarRemaining == 7)
    }

    @Test func `should use the saved key when there is no environment key and no key file`() async throws {
        let settings = InMemoryProviderSettings()
        settings.setValue("/nonexistent/openuncensored.json", "keyFile", forProvider: "openuncensored")
        let provider = try make(environment: ["OPENUNCENSORED_API_KEY": " \n "], settings: settings,
                                replies: ["Bearer personal": credits(remaining: "10")])
        #expect(try await provider.refreshPlain().quotas.first?.dollarRemaining == 10)
    }

    @Test func `should never read this Mac's key or key file for an added account`() throws {
        let provider = try make()

        let added = try #require(try provider.definition.dataSources(forAccount: [:]).first)

        #expect(added.credential == .firstOf([.setting("apiKey")]))   // the variable and the key file are this Mac's
    }

    @Test func `should read an added account's own saved key only`() async throws {
        let vault = MemoryVault(["openuncensored.apiKey": "personal"])
        let settings = InMemoryProviderSettings()
        let provider = try make(environment: ["OPENUNCENSORED_API_KEY": "environment"], vault: vault, settings: settings,
                                replies: ["Bearer environment": credits(remaining: "40"), "Bearer work": credits(remaining: "7.5")])
        let work = try provider.accounts.add(filling: ["apiKey": "work"])

        #expect(try await provider.refresh(work).quotas.first?.dollarRemaining == Decimal(string: "7.5"))
        vault.secrets["\(work.id).apiKey"] = nil
        await #expect(throws: UsageError.authenticationRequired) { try await provider.refresh(work) }
    }

    @Test func `should read the gateway usage file's OpenUncensored requests by base url, whatever key served them`() throws {
        let history = try #require(try ProviderFactory.builtIn("openuncensored").defaultAccountHistory)
        #expect(history.records.shapes.first?.where == Match(path: "$.base_url", equals: .string("https://api.openuncensored.com/v1")))
        #expect(!UsageHistory(log: DataSources.makeUsageLog(history, environment: { _ in nil })).knowsCost)
    }
}

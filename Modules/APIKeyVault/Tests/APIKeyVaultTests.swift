import Foundation
import Testing
@testable import APIKeyVault

// Every key in this file is fake. None of them is valid anywhere.

@Suite
struct KeyMaskTests {
    @Test
    func `should keep a short hyphenated prefix and the last four characters`() {
        #expect(KeyMask.maskedTail(for: "sk-testfakekey00000000a8f2") == "sk-••••a8f2")
        #expect(KeyMask.maskedTail(for: "sk-or-v1-testfakekey000091bc") == "sk-or-••••91bc")
        #expect(KeyMask.maskedTail(for: "sk-ant-api03-testfakekey0000c0de") == "sk-ant-••••c0de")
        #expect(KeyMask.maskedTail(for: "sk-proj-testfakekey00009999") == "sk-proj-••••9999")
    }

    @Test
    func `should keep a known bare prefix`() {
        #expect(KeyMask.maskedTail(for: "AIzaTestFakeKey0000000Qk3s") == "AIza••••Qk3s")
        #expect(KeyMask.maskedTail(for: "snxtestfakekey00001234") == "snx••••1234")
    }

    @Test
    func `should show no prefix when the key has none it knows`() {
        #expect(KeyMask.maskedTail(for: "testfakekey00000000abcd") == "••••abcd")
        #expect(KeyMask.maskedTail(for: "longsegment-testfakekey0000abcd") == "••••abcd")
    }

    @Test
    func `should show only dots for a very short key`() {
        #expect(KeyMask.maskedTail(for: "") == "••••")
        #expect(KeyMask.maskedTail(for: "sk-0000") == "••••")
        #expect(KeyMask.maskedTail(for: "fake-key-01") == "••••")
        // Long enough overall, but too little would stay hidden behind the prefix.
        #expect(KeyMask.maskedTail(for: "sk-or-abcdef") == "••••")
    }

    @Test
    func `should ignore surrounding whitespace`() {
        #expect(KeyMask.maskedTail(for: "  sk-testfakekey00000000a8f2\n") == "sk-••••a8f2")
    }
}

@Suite
struct MetadataSecrecyTests {
    static let fakeKey = "test-fake-key-0000-do-not-store-9f3e"

    @Test
    func `should never encode the key into metadata JSON`() throws {
        let item = APIKeyMetadata(
            providerName: "DeepSeek",
            providerType: .deepseek,
            note: "Hermes backup model",
            maskedTail: KeyMask.maskedTail(for: Self.fakeKey)
        )
        let json = try #require(String(data: FileAPIKeyMetadataStore.encoder().encode([item]), encoding: .utf8))
        #expect(!json.contains(Self.fakeKey))
        #expect(!json.contains("do-not-store"))
        #expect(json.contains("Hermes backup model"))
        #expect(json.contains("••••9f3e"))
    }

    @Test @MainActor
    func `should keep the key out of the metadata file and in the secret store`() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("apikeyvault-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("api-keys-metadata.json")
        let secrets = InMemorySecretStore()
        let vault = APIKeyVault(
            metadataStore: FileAPIKeyMetadataStore(fileURL: fileURL),
            secretStore: secrets,
            fetcher: StubFetcher(),
            unlocker: FixedUnlocker(true),
            clipboard: ClipboardAutoClear(pasteboard: FakePasteboard())
        )
        let item = try vault.add(provider: .soniox, key: Self.fakeKey, note: "Classroom live transcription")

        let contents = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(!contents.contains(Self.fakeKey))
        #expect(contents.contains("Classroom live transcription"))
        #expect(try secrets.secret(for: item.id) == Self.fakeKey)

        let mode = try FileManager.default.attributesOfItem(atPath: fileURL.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)

        // A reload reads the same row back.
        #expect(FileAPIKeyMetadataStore(fileURL: fileURL).load() == vault.items)

        // Deleting removes both halves.
        try vault.delete(id: item.id)
        #expect(try secrets.secret(for: item.id) == nil)
        #expect(FileAPIKeyMetadataStore(fileURL: fileURL).load().isEmpty)
    }

    @Test @MainActor
    func `should keep the stored key when an edit leaves the key blank`() throws {
        let secrets = InMemorySecretStore()
        let vault = APIKeyVault(
            metadataStore: InMemoryAPIKeyMetadataStore(),
            secretStore: secrets,
            fetcher: StubFetcher(),
            unlocker: FixedUnlocker(true),
            clipboard: ClipboardAutoClear(pasteboard: FakePasteboard())
        )
        let item = try vault.add(provider: .custom, customName: "Groq", key: Self.fakeKey, note: "a")
        try vault.update(id: item.id, provider: .custom, customName: "Groq Cloud", key: "", note: "b")
        #expect(try secrets.secret(for: item.id) == Self.fakeKey)
        #expect(vault.items.first?.providerName == "Groq Cloud")
        #expect(vault.items.first?.note == "b")
        #expect(vault.items.first?.maskedTail == item.maskedTail)

        #expect(throws: APIKeyVault.VaultError.emptyName) {
            try vault.add(provider: .custom, customName: "  ", key: Self.fakeKey, note: "")
        }
        #expect(throws: APIKeyVault.VaultError.emptyKey) {
            try vault.add(provider: .openai, key: "   ", note: "")
        }
    }
}

@Suite
struct BalanceParserTests {
    @Test
    func `should read DeepSeek's balance and prefer USD`() throws {
        let json = Data("""
        {"is_available":true,"balance_infos":[
          {"currency":"CNY","total_balance":"110.00","granted_balance":"10.00","topped_up_balance":"100.00"},
          {"currency":"USD","total_balance":"18.40","granted_balance":"0.00","topped_up_balance":"18.40"}
        ]}
        """.utf8)
        let balance = try #require(BalanceParser.deepSeek(json))
        #expect(balance == KeyBalance(amount: Decimal(string: "18.40")!, currency: "USD"))
        #expect(balance.pillText == "$18.40 left")
    }

    @Test
    func `should show yuan and other currencies`() throws {
        let cny = Data(#"{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"1234.5"}]}"#.utf8)
        #expect(try #require(BalanceParser.deepSeek(cny)).pillText == "¥1,234.50 left")
        let eur = Data(#"{"balance_infos":[{"currency":"EUR","total_balance":"3"}]}"#.utf8)
        #expect(try #require(BalanceParser.deepSeek(eur)).pillText == "EUR 3.00 left")
    }

    @Test
    func `should read nothing from a malformed or error DeepSeek reply`() {
        #expect(BalanceParser.deepSeek(Data(#"{"error":{"message":"Authentication Fails"}}"#.utf8)) == nil)
        #expect(BalanceParser.deepSeek(Data("not json".utf8)) == nil)
        #expect(BalanceParser.deepSeek(Data(#"{"balance_infos":[]}"#.utf8)) == nil)
    }

    @Test
    func `should read OpenRouter credits as total minus usage without float noise`() throws {
        let json = Data(#"{"data":{"total_credits":20.1,"total_usage":7.6}}"#.utf8)
        let balance = try #require(BalanceParser.openRouterCredits(json))
        #expect(balance.amount == Decimal(string: "12.5")!)
        #expect(balance.pillText == "$12.50 left")
    }

    @Test
    func `should read OpenRouter's key endpoint as the fallback`() throws {
        let remaining = Data(#"{"data":{"label":"x","usage":3.5,"limit":20,"limit_remaining":16.5}}"#.utf8)
        #expect(try #require(BalanceParser.openRouterKey(remaining)).pillText == "$16.50 left")
        let computed = Data(#"{"data":{"usage":7.5,"limit":20,"limit_remaining":null}}"#.utf8)
        #expect(try #require(BalanceParser.openRouterKey(computed)).pillText == "$12.50 left")
        let unlimited = Data(#"{"data":{"usage":7.5,"limit":null,"limit_remaining":null}}"#.utf8)
        #expect(BalanceParser.openRouterKey(unlimited) == nil)
        #expect(BalanceParser.openRouterCredits(Data(#"{"error":{"code":401}}"#.utf8)) == nil)
    }

    @Test
    func `should never show a negative balance`() throws {
        let json = Data(#"{"data":{"total_credits":5,"total_usage":7.25}}"#.utf8)
        #expect(try #require(BalanceParser.openRouterCredits(json)).pillText == "$0.00 left")
    }
}

@Suite
struct BalanceCacheTests {
    let id = UUID()
    let start = Date(timeIntervalSince1970: 1_000_000)
    let balance = KeyBalance(amount: 18.4, currency: "USD")

    @Test
    func `should be stale before anything was read`() {
        #expect(BalanceCache(ttl: 300).lookup(id, now: start) == .stale)
    }

    @Test
    func `should be fresh within the TTL and stale after it`() {
        var cache = BalanceCache(ttl: 300)
        cache.store(balance, for: id, at: start)
        #expect(cache.lookup(id, now: start) == .fresh(balance))
        #expect(cache.lookup(id, now: start.addingTimeInterval(299)) == .fresh(balance))
        #expect(cache.lookup(id, now: start.addingTimeInterval(300)) == .stale)
        #expect(cache.lastKnown(id) == balance)
    }

    @Test
    func `should remember a failed read for the TTL too`() {
        var cache = BalanceCache(ttl: 300)
        cache.store(nil, for: id, at: start)
        #expect(cache.lookup(id, now: start.addingTimeInterval(60)) == .fresh(nil))
        #expect(cache.lookup(id, now: start.addingTimeInterval(301)) == .stale)
    }

    @Test
    func `should be stale when the clock went backwards or the entry was removed`() {
        var cache = BalanceCache(ttl: 300)
        cache.store(balance, for: id, at: start)
        #expect(cache.lookup(id, now: start.addingTimeInterval(-10)) == .stale)
        cache.remove(id)
        #expect(cache.lookup(id, now: start) == .stale)
    }

    @Test @MainActor
    func `should fetch only balance providers and reuse the cache within the TTL`() async throws {
        let fetcher = StubFetcher(KeyBalance(amount: 12.5, currency: "USD"))
        let clock = TestClock(start)
        let vault = APIKeyVault(
            metadataStore: InMemoryAPIKeyMetadataStore(),
            secretStore: InMemorySecretStore(),
            fetcher: fetcher,
            unlocker: FixedUnlocker(true),
            clipboard: ClipboardAutoClear(pasteboard: FakePasteboard()),
            now: { clock.now }
        )
        let router = try vault.add(provider: .openrouter, key: "sk-or-v1-test-fake-key-0000", note: "")
        let gemini = try vault.add(provider: .gemini, key: "AIzaTestFakeKey000000000000", note: "")

        await vault.refreshBalances()
        #expect(fetcher.calls == [.openrouter])
        #expect(vault.balances[router.id]?.pillText == "$12.50 left")
        #expect(vault.balances[gemini.id] == nil)

        clock.now = start.addingTimeInterval(120)
        await vault.refreshBalances()
        #expect(fetcher.calls == [.openrouter])

        clock.now = start.addingTimeInterval(400)
        await vault.refreshBalances()
        #expect(fetcher.calls == [.openrouter, .openrouter])

        await vault.refreshBalances(force: true)
        #expect(fetcher.calls.count == 3)
    }
}

@Suite @MainActor
struct ClipboardClearTests {
    @Test
    func `should clear only when the change count still matches`() {
        #expect(ClipboardAutoClear.shouldClear(recordedChangeCount: 7, currentChangeCount: 7))
        #expect(!ClipboardAutoClear.shouldClear(recordedChangeCount: 7, currentChangeCount: 8))
    }

    @Test
    func `should clear the clipboard after the countdown when nothing else was copied`() {
        let pasteboard = FakePasteboard()
        let guardian = ClipboardAutoClear(pasteboard: pasteboard, duration: 3, tick: .seconds(3600))
        guardian.copy("test-fake-key-0000")
        #expect(pasteboard.contents == "test-fake-key-0000")
        #expect(guardian.secondsRemaining == 3)
        guardian.advance()
        guardian.advance()
        #expect(guardian.secondsRemaining == 1)
        #expect(pasteboard.contents != nil)
        guardian.advance()
        #expect(pasteboard.contents == nil)
        #expect(pasteboard.clears == 1)
        #expect(guardian.secondsRemaining == nil)
    }

    @Test
    func `should leave the clipboard alone when something else was copied`() {
        let pasteboard = FakePasteboard()
        let guardian = ClipboardAutoClear(pasteboard: pasteboard, duration: 3, tick: .seconds(3600))
        guardian.copy("test-fake-key-0000")
        pasteboard.userCopies("something the user copied")
        guardian.advance()
        #expect(guardian.secondsRemaining == nil)
        guardian.advance()
        guardian.advance()
        #expect(pasteboard.contents == "something the user copied")
        #expect(pasteboard.clears == 0)
    }

    @Test
    func `should copy only after the owner unlocks`() async throws {
        let pasteboard = FakePasteboard()
        let secrets = InMemorySecretStore()
        func vault(_ unlocks: Bool) -> APIKeyVault {
            APIKeyVault(
                metadataStore: InMemoryAPIKeyMetadataStore(),
                secretStore: secrets,
                fetcher: StubFetcher(),
                unlocker: FixedUnlocker(unlocks),
                clipboard: ClipboardAutoClear(pasteboard: pasteboard, tick: .seconds(3600))
            )
        }
        let locked = vault(false)
        let item = try locked.add(provider: .claude, key: "sk-ant-api03-test-fake-key-0000", note: "")
        #expect(await locked.copy(id: item.id) == .notUnlocked)
        #expect(pasteboard.contents == nil)

        let unlocked = vault(true)
        #expect(await unlocked.copy(id: item.id) == .copied)
        #expect(pasteboard.contents == "sk-ant-api03-test-fake-key-0000")
        #expect(unlocked.clipboard.secondsRemaining == 30)
        #expect(await unlocked.copy(id: UUID()) == .missingSecret)
    }
}

/// The real Keychain, under a test-only service and with a fake key. Opt-in
/// (`APIKEYVAULT_KEYCHAIN_TESTS=1`), since it writes to the login keychain.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["APIKEYVAULT_KEYCHAIN_TESTS"] == "1"))
struct KeychainRoundTripTests {
    @Test
    func `should write, read, update and delete a fake key`() throws {
        let store = KeychainSecretStore(service: "com.teonlee.quotabar.apikeys.tests")
        let id = UUID()
        defer { try? store.deleteSecret(for: id) }
        try store.setSecret("test-fake-key-0000", for: id)
        #expect(try store.secret(for: id) == "test-fake-key-0000")
        try store.setSecret("test-fake-key-0001", for: id)
        #expect(try store.secret(for: id) == "test-fake-key-0001")
        try store.deleteSecret(for: id)
        #expect(try store.secret(for: id) == nil)
        print("APIKeyVault keychain backend in this process: \(store.writeBackend.rawValue)")
    }
}

// MARK: - Fakes

@MainActor
final class FakePasteboard: SecretPasteboard {
    private(set) var changeCount = 0
    private(set) var contents: String?
    private(set) var clears = 0

    func writeSecret(_ secret: String) -> Int {
        changeCount += 1
        contents = secret
        return changeCount
    }

    func clear() {
        changeCount += 1
        contents = nil
        clears += 1
    }

    func userCopies(_ text: String) {
        changeCount += 1
        contents = text
    }
}

final class StubFetcher: BalanceFetching, @unchecked Sendable {
    private let lock = NSLock()
    private let result: KeyBalance?
    private var _calls: [APIKeyProvider] = []

    init(_ result: KeyBalance? = nil) { self.result = result }

    var calls: [APIKeyProvider] { lock.withLock { _calls } }

    func balance(for provider: APIKeyProvider, key: String) async -> KeyBalance? {
        lock.withLock { _calls.append(provider) }
        return provider.supportsBalance ? result : nil
    }
}

final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var _now: Date
    init(_ now: Date) { _now = now }
    var now: Date {
        get { lock.withLock { _now } }
        set { lock.withLock { _now = newValue } }
    }
}

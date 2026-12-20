import Foundation
import Observation
import Diagnostics

/// The API Keys tab's model: the rows (metadata only — never a raw key), their
/// balances, and add / edit / delete / copy. App-lifetime, so a pending
/// clipboard clear outlives the popover.
@MainActor
@Observable
public final class APIKeyVault {
    public enum CopyOutcome: Equatable, Sendable {
        case copied
        case notUnlocked
        case missingSecret
    }

    public enum VaultError: Error, Equatable {
        case emptyKey
        case emptyName
        case notFound
    }

    public private(set) var items: [APIKeyMetadata] = []
    /// Balances to show, by row. Only DeepSeek and OpenRouter rows ever have one.
    public private(set) var balances: [UUID: KeyBalance] = [:]
    public private(set) var isRefreshingBalances = false
    /// A short message for the last failed action (no secret in it).
    public var lastError: String?

    public let clipboard: ClipboardAutoClear

    @ObservationIgnored private let metadataStore: APIKeyMetadataStoring
    @ObservationIgnored private let secretStore: SecretStoring
    @ObservationIgnored private let fetcher: BalanceFetching
    @ObservationIgnored private let unlocker: SecretUnlocking
    @ObservationIgnored private var cache: BalanceCache
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored public var beforeUnlock: (@MainActor () -> Void)?

    public init(
        metadataStore: APIKeyMetadataStoring,
        secretStore: SecretStoring,
        fetcher: BalanceFetching,
        unlocker: SecretUnlocking,
        clipboard: ClipboardAutoClear,
        cacheTTL: TimeInterval = 300,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.metadataStore = metadataStore
        self.secretStore = secretStore
        self.fetcher = fetcher
        self.unlocker = unlocker
        self.clipboard = clipboard
        self.cache = BalanceCache(ttl: cacheTTL)
        self.now = now
        self.items = metadataStore.load()
    }

    // MARK: - Add / edit / delete

    /// Adds a row: the secret goes to the Keychain, its metadata to the file.
    @discardableResult
    public func add(provider: APIKeyProvider, customName: String = "", key rawKey: String, note: String) throws -> APIKeyMetadata {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw VaultError.emptyKey }
        let name = try Self.name(for: provider, customName: customName)
        let stamp = wholeSecondNow()
        let item = APIKeyMetadata(
            providerName: name,
            providerType: provider,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            maskedTail: KeyMask.maskedTail(for: key),
            createdAt: stamp,
            updatedAt: stamp
        )
        try secretStore.setSecret(key, for: item.id)
        do {
            try metadataStore.save(items + [item])
        } catch {
            try? secretStore.deleteSecret(for: item.id)
            throw error
        }
        items.append(item)
        return item
    }

    /// Edits a row. A blank `key` keeps the stored secret.
    public func update(id: UUID, provider: APIKeyProvider, customName: String = "", key rawKey: String, note: String) throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else { throw VaultError.notFound }
        var item = items[index]
        item.providerName = try Self.name(for: provider, customName: customName)
        if item.providerType != provider {
            item.colorHex = provider.colorHex
        }
        item.providerType = provider
        item.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            try secretStore.setSecret(key, for: id)
            item.maskedTail = KeyMask.maskedTail(for: key)
        }
        item.updatedAt = wholeSecondNow()
        var next = items
        next[index] = item
        try metadataStore.save(next)
        items = next
        if !key.isEmpty || !provider.supportsBalance {
            cache.remove(id)
            balances.removeValue(forKey: id)
        }
    }

    /// Deletes both the Keychain item and the row's metadata.
    public func delete(id: UUID) throws {
        try secretStore.deleteSecret(for: id)
        let next = items.filter { $0.id != id }
        try metadataStore.save(next)
        items = next
        cache.remove(id)
        balances.removeValue(forKey: id)
    }

    /// Metadata dates are stored as ISO 8601, to the second; stamping whole
    /// seconds keeps a reloaded row equal to the one in memory.
    private func wholeSecondNow() -> Date {
        Date(timeIntervalSince1970: now().timeIntervalSince1970.rounded(.down))
    }

    static func name(for provider: APIKeyProvider, customName: String) throws -> String {
        guard provider == .custom else { return provider.displayName }
        let name = customName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw VaultError.emptyName }
        return name
    }

    // MARK: - Copy

    /// Touch ID (or the password), then the secret onto the clipboard, cleared
    /// in 30 s. The secret is held only for the duration of this call.
    @discardableResult
    public func copy(id: UUID) async -> CopyOutcome {
        beforeUnlock?()
        guard await unlocker.unlock(reason: "Unlock API key to copy") else { return .notUnlocked }
        let secret: String?
        do {
            secret = try secretStore.secret(for: id)
        } catch {
            AppLog.credentials.warning("API key vault: Keychain read failed (\(String(describing: error)))")
            secret = nil
        }
        guard let secret, !secret.isEmpty else { return .missingSecret }
        clipboard.copy(secret)
        return .copied
    }

    // MARK: - Balances

    /// Reads DeepSeek's and OpenRouter's balances on a background task —
    /// cached for the TTL unless `force`. Failures show no pill.
    public func refreshBalances(force: Bool = false) async {
        if force { cache.removeAll() }
        let due = items.filter { item in
            guard item.providerType.supportsBalance else { return false }
            switch cache.lookup(item.id, now: now()) {
            case .fresh(let balance):
                balances[item.id] = balance
                return false
            case .stale:
                return true
            }
        }
        guard !due.isEmpty, !isRefreshingBalances else { return }
        isRefreshingBalances = true
        defer { isRefreshingBalances = false }

        let secretStore = self.secretStore
        let fetcher = self.fetcher
        let results = await withTaskGroup(of: (UUID, KeyBalance?).self) { group in
            for item in due {
                let id = item.id
                let provider = item.providerType
                group.addTask {
                    guard let key = try? secretStore.secret(for: id), !key.isEmpty else { return (id, nil) }
                    return (id, await fetcher.balance(for: provider, key: key))
                }
            }
            var collected: [(UUID, KeyBalance?)] = []
            for await result in group { collected.append(result) }
            return collected
        }
        let stamp = now()
        for (id, balance) in results where items.contains(where: { $0.id == id }) {
            cache.store(balance, for: id, at: stamp)
            balances[id] = balance
        }
    }
}

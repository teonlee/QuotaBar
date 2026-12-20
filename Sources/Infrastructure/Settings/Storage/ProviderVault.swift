import Domain
import Foundation

/// The vault definition-driven providers read their keys from — AyBar's credential
/// store, under `provider.<id>.<name>`. A definition names the key; the value
/// lives only here.
public struct ProviderVault: SecretVault, @unchecked Sendable {
    private let credentials: any CredentialRepository
    /// UserDefaults is thread-safe. Only the default login can read a legacy key.
    private let legacyStore: UserDefaults

    public init(credentials: any CredentialRepository = FileCredentialRepository.shared, legacyStore: UserDefaults = .standard) {
        self.credentials = credentials
        self.legacyStore = legacyStore
    }

    /// QuotaBar has a new preferences domain. Seed only the legacy provider
    /// preference keys so the normal credential migration can read them.
    public static func inheritLegacyPreferences(in defaults: UserDefaults = .standard) {
        let marker = "quotaBarInheritedProviderPreferences"
        guard Bundle.main.bundleIdentifier == "com.teon.quotabar", !defaults.bool(forKey: marker) else { return }
        let oldValues = defaults.persistentDomain(forName: "com.tanguc.aybar") ?? [:]
        let keys = legacyKeys.values.map(\.userDefaults) + [JSONSettingsRepository.legacyCopilotUsernameKey]
        for key in keys where defaults.object(forKey: key) == nil {
            if let value = oldValues[key] as? String { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: marker)
    }

    public func secret(_ name: String, provider: String) -> String? {
        if let migration = migration(name, provider: provider) { return migration.get() }
        return credentials.get(forKey: Self.key(name, provider: provider))
    }

    public func save(_ value: String, _ name: String, provider: String) {
        if let migration = migration(name, provider: provider) { migration.save(value) }
        else { credentials.save(value, forKey: Self.key(name, provider: provider)) }
    }

    @discardableResult
    public func delete(_ name: String, provider: String) -> Bool {
        if let migration = migration(name, provider: provider) { return migration.delete() }
        return credentials.delete(forKey: Self.key(name, provider: provider))
    }

    /// Where a default login's key was kept before its provider became a
    /// definition: a UserDefaults entry, and for some an older Keychain item.
    /// A migrating provider adds a row here, never a branch.
    private static let legacyKeys: [String: (userDefaults: String, keychain: String?)] = [
        "provider.deepseek.apiKey": ("com.tanguc.aybar.credentials.deepseek-api-key", nil),
        "provider.minimax.apiKey": ("com.tanguc.aybar.credentials.minimax-api-key", nil),
        "provider.vercel-gateway.apiKey": ("com.tanguc.aybar.credentials.vercel-api-key", CredentialKey.vercelApiKey),
        "provider.zai.apiKey": ("com.tanguc.aybar.credentials.zai-api-key", CredentialKey.zaiApiKey),
        "provider.copilot.token": ("com.tanguc.aybar.credentials.github-copilot-token", CredentialKey.githubToken),
        "provider.alibaba.apiKey": ("com.tanguc.aybar.credentials.alibaba-api-key", nil),
        "provider.alibaba.cookie": ("com.tanguc.aybar.credentials.alibaba-manual-cookie", nil),
    ]

    static func key(_ name: String, provider: String) -> String {
        "provider.\(provider).\(name)"
    }

    private func migration(_ name: String, provider: String) -> SecureCredentialMigration? {
        // Compatibility lives at storage's boundary, never in the provider runtime.
        // Exact default-login keys only: an added login never inherits this entry.
        let key = Self.key(name, provider: provider)
        guard let legacy = Self.legacyKeys[key] else { return nil }
        return SecureCredentialMigration(secureStore: credentials, legacyStore: legacyStore, secureKey: key,
                                         legacyKey: legacy.userDefaults, legacySecureKey: legacy.keychain)
    }
}

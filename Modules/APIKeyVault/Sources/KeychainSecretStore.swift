import Foundation
import Security
import Diagnostics

/// Where the vault keeps the secrets themselves.
public protocol SecretStoring: Sendable {
    func setSecret(_ secret: String, for id: UUID) throws
    func secret(for id: UUID) throws -> String?
    func deleteSecret(for id: UUID) throws
}

public struct KeychainError: Error, Equatable, CustomStringConvertible {
    public let status: OSStatus
    public init(_ status: OSStatus) { self.status = status }
    public var description: String { "Keychain error \(status)" }
}

/// Generic-password items: service `com.teonlee.quotabar.apikeys`, account = the
/// row's UUID.
///
/// Prefers the data-protection keychain (`kSecUseDataProtectionKeychain`), whose
/// items belong to the app's identity rather than to a cdhash in an ACL, so an
/// ad-hoc rebuild doesn't make them ask for the login password. That keychain
/// needs an application identifier the ad-hoc build doesn't have; when it
/// answers `errSecMissingEntitlement` (-34018) the store falls back, for good,
/// to the legacy file (login) keychain. Reads and deletes look in both, so an
/// item written by either path is found.
public final class KeychainSecretStore: SecretStoring, @unchecked Sendable {
    public static let defaultService = "com.teonlee.quotabar.apikeys"

    public enum Backend: String, Sendable {
        case dataProtection = "data-protection keychain"
        case legacy = "legacy login keychain"
    }

    public let service: String
    private let lock = NSLock()
    private var dataProtectionUnavailable = false

    public init(service: String = KeychainSecretStore.defaultService) {
        self.service = service
    }

    /// The keychain new items go to: data protection until it has refused once.
    public var writeBackend: Backend {
        lock.withLock { dataProtectionUnavailable ? .legacy : .dataProtection }
    }

    private func baseQuery(_ id: UUID, _ backend: Backend) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
        ]
        if backend == .dataProtection {
            query[kSecUseDataProtectionKeychain as String] = true
        }
        return query
    }

    private func markDataProtectionUnavailable(_ status: OSStatus) -> Bool {
        guard status == errSecMissingEntitlement else { return false }
        let first = lock.withLock { () -> Bool in
            defer { dataProtectionUnavailable = true }
            return !dataProtectionUnavailable
        }
        if first {
            AppLog.credentials.info("API key vault: data-protection keychain unavailable (\(status)); using the legacy login keychain")
        }
        return true
    }

    private var readOrder: [Backend] {
        lock.withLock { dataProtectionUnavailable ? [.legacy] : [.dataProtection, .legacy] }
    }

    public func setSecret(_ secret: String, for id: UUID) throws {
        let data = Data(secret.utf8)
        if writeBackend == .dataProtection {
            let status = upsert(data, id, .dataProtection)
            if status == errSecSuccess {
                // A copy left in the other keychain by an earlier path is stale now.
                _ = SecItemDelete(baseQuery(id, .legacy) as CFDictionary)
                return
            }
            guard markDataProtectionUnavailable(status) else { throw KeychainError(status) }
        }
        let status = upsert(data, id, .legacy)
        guard status == errSecSuccess else { throw KeychainError(status) }
    }

    private func upsert(_ data: Data, _ id: UUID, _ backend: Backend) -> OSStatus {
        let query = baseQuery(id, backend)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        guard status == errSecItemNotFound else { return status }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrLabel as String] = "QuotaBar API key"
        if backend == .dataProtection {
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        }
        return SecItemAdd(add as CFDictionary, nil)
    }

    public func secret(for id: UUID) throws -> String? {
        for backend in readOrder {
            var query = baseQuery(id, backend)
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            switch status {
            case errSecSuccess:
                guard let data = result as? Data else { return nil }
                return String(data: data, encoding: .utf8)
            case errSecItemNotFound:
                continue
            default:
                if backend == .dataProtection, markDataProtectionUnavailable(status) { continue }
                throw KeychainError(status)
            }
        }
        return nil
    }

    public func deleteSecret(for id: UUID) throws {
        for backend in readOrder {
            let status = SecItemDelete(baseQuery(id, backend) as CFDictionary)
            switch status {
            case errSecSuccess, errSecItemNotFound:
                continue
            default:
                if backend == .dataProtection, markDataProtectionUnavailable(status) { continue }
                throw KeychainError(status)
            }
        }
    }
}

/// Secrets kept in memory — tests and previews.
public final class InMemorySecretStore: SecretStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var secrets: [UUID: String] = [:]

    public init() {}

    public func setSecret(_ secret: String, for id: UUID) throws {
        lock.withLock { secrets[id] = secret }
    }

    public func secret(for id: UUID) throws -> String? {
        lock.withLock { secrets[id] }
    }

    public func deleteSecret(for id: UUID) throws {
        lock.withLock { _ = secrets.removeValue(forKey: id) }
    }

    public var count: Int { lock.withLock { secrets.count } }
}

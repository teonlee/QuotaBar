import Crypto
import Foundation
import Quotas

/// Coordinates the writes the app can control. Credential readers also check
/// their store again, because an external CLI does not take these locks.
actor CredentialRenewals {
    static let shared = CredentialRenewals()

    enum Key: Hashable, Sendable {
        case session(String)
        case file(URL, record: String?)
        case keychain(service: String, account: String?)
        case grant(issuer: String, fingerprint: SHA256.Digest)
    }

    private struct Backoff {
        let attempts: Int
        let until: Date
        let reason: UsageError
    }

    private var occupied: Set<Key> = []
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var failures: [Key: Backoff] = [:]
    // A copied file can still hold a single-use token we already exchanged.
    // Remember only the digest and expire it along with process-local backoff.
    private var exchanged: [Key: Date] = [:]

    func withAccess<Value: Sendable>(
        to keys: Set<Key>, _ operation: @Sendable () async throws -> Value
    ) async throws -> Value {
        while !keys.isDisjoint(with: occupied) {
            try Task.checkCancellation()
            await withCheckedContinuation { waiters.append($0) }
        }
        try Task.checkCancellation()
        occupied.formUnion(keys)
        defer {
            occupied.subtract(keys)
            let waiting = waiters
            waiters.removeAll(keepingCapacity: true)
            for waiter in waiting { waiter.resume() }
        }
        return try await operation()
    }

    func blocked(_ keys: Set<Key>, at now: Date) -> UsageError? {
        keys.compactMap { failures[$0] }.filter { $0.until > now }
            .max { $0.until < $1.until }?.reason
    }

    func wasExchanged(_ grant: Key, at now: Date) -> Bool {
        exchanged[grant].map { $0 > now } ?? false
    }

    func failed(_ keys: Set<Key>, because reason: UsageError, at now: Date) {
        prune(at: now)
        let attempts = min(6, 1 + (keys.compactMap { failures[$0]?.attempts }.max() ?? 0))
        let delay = min(24 * 3600, 45 * 60 * pow(2, Double(attempts - 1)))
        let deadline = now.addingTimeInterval(delay)
        let until: Date
        if case .rateLimited(let retryAt) = reason {
            until = max(deadline, retryAt)
        } else {
            until = deadline
        }
        for key in keys {
            failures[key] = Backoff(attempts: attempts, until: until, reason: reason)
        }
    }

    func succeeded(_ keys: Set<Key>, exchanged grant: Key?, at now: Date) {
        prune(at: now)
        for key in keys { failures[key] = nil }
        if let grant { exchanged[grant] = now.addingTimeInterval(8 * 86_400) }
    }

    private func prune(at now: Date) {
        failures = failures.filter { $0.value.until > now.addingTimeInterval(-86_400) }
        exchanged = exchanged.filter { $0.value > now }
    }
}

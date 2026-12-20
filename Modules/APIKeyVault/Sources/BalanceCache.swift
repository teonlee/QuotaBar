import Foundation

/// The last balance read for each key, kept in memory for `ttl` seconds. A
/// failed read is remembered too (as `nil`), so an invalid key or an offline
/// Mac isn't asked again on every open.
public struct BalanceCache: Sendable {
    public struct Entry: Equatable, Sendable {
        public let balance: KeyBalance?
        public let fetchedAt: Date
    }

    public enum Lookup: Equatable, Sendable {
        /// Read within the TTL: show this (nil = show nothing).
        case fresh(KeyBalance?)
        /// Never read, or read too long ago: fetch again.
        case stale
    }

    public let ttl: TimeInterval
    private var entries: [UUID: Entry] = [:]

    public init(ttl: TimeInterval = 300) {
        self.ttl = ttl
    }

    public func lookup(_ id: UUID, now: Date = Date()) -> Lookup {
        guard let entry = entries[id], now.timeIntervalSince(entry.fetchedAt) < ttl,
              now >= entry.fetchedAt else { return .stale }
        return .fresh(entry.balance)
    }

    /// The last balance read, however old — what a row shows while it refreshes.
    public func lastKnown(_ id: UUID) -> KeyBalance? {
        entries[id]?.balance
    }

    public mutating func store(_ balance: KeyBalance?, for id: UUID, at now: Date = Date()) {
        entries[id] = Entry(balance: balance, fetchedAt: now)
    }

    public mutating func remove(_ id: UUID) {
        entries.removeValue(forKey: id)
    }

    public mutating func removeAll() {
        entries.removeAll()
    }
}

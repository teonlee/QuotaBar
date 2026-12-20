import Quotas
import Providers
import Monitoring
import Foundation

/// A position in the compact menu bar for one login.
public struct MenuBarCompactSlot: Codable, Sendable, Equatable {
    /// The short slot label in the tooltip.
    public var label: String
    /// The product whose quota the slot shows.
    public var providerId: String
    /// The login ID, email, or display name, matched case-insensitively.
    /// Empty: the next login of `providerId` no other slot has claimed, in lineup order.
    public var account: String
    /// A one-character account badge for a provider with multiple visible slots.
    public var badge: String?

    public init(label: String, providerId: String, account: String = "", badge: String? = nil) {
        self.label = label
        self.providerId = providerId
        self.account = account
        self.badge = badge
    }

    private enum CodingKeys: String, CodingKey { case label, providerId, account, badge }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        label = try container.decode(String.self, forKey: .label)
        providerId = try container.decode(String.self, forKey: .providerId)
        account = try container.decodeIfPresent(String.self, forKey: .account) ?? ""
        badge = try? container.decode(String.self, forKey: .badge)
    }
}

/// A compact quota reading, with a tooltip line even when the reading is unavailable.
public struct MenuBarCompactCell: Sendable, Equatable {
    public let providerId: String
    public let value: String?
    public let detail: String
    public private(set) var badge: String?
    /// Local (Teon) addition: true while the value is a reset countdown shown
    /// because the quota is used up; the menu bar draws a small red dot before it.
    public let isCountdown: Bool

    static func suggestedBadge(folder: String?, email: String?, label: String) -> String? {
        let profile = folder.flatMap { UUID(uuidString: $0) == nil ? $0 : nil }
        let domain = email.flatMap { address in
            address.lastIndex(of: "@").map { String(address[address.index(after: $0)...]) }
        }
        for source in [profile, domain, label].compactMap({ $0 }) {
            let tokens = source.lowercased().split { !$0.isLetter && !$0.isNumber }
            if let alias = tokens.lazy.compactMap({ token -> String? in
                if token.contains("gmail") { return "g" }
                if token.contains("utm") { return "u" }
                return nil
            }).first {
                return alias
            }
            if let first = tokens.joined().first(where: \.isLetter) { return String(first) }
        }
        return nil
    }

    static func assigningBadges(
        to readings: [(cell: Self, override: String?, suggestion: String?)]
    ) -> [Self] {
        var cells = readings.map(\.cell)
        let visible = readings.indices.filter { cells[$0].value != nil }
        let groups = Dictionary(grouping: visible, by: { cells[$0].providerId })
        for indices in groups.values where indices.count > 1 {
            let overrides = indices.map { index in
                readings[index].override?.trimmingCharacters(in: .whitespacesAndNewlines)
            }.map { $0?.count == 1 ? $0 : nil }
            let candidates = zip(indices, overrides).map { index, override in
                override ?? readings[index].suggestion
            }
            let counts = Dictionary(grouping: candidates.compactMap { $0?.lowercased() }, by: { $0 })
            for (position, index) in indices.enumerated() {
                let unique = candidates[position].flatMap { counts[$0.lowercased()]?.count == 1 ? $0 : nil }
                // Continue after 9 with uppercase letters to keep the badge one character wide.
                let positions = Array("123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ")
                cells[index].badge = overrides[position] ?? unique ?? String(positions[position % positions.count])
            }
        }
        return cells
    }

    init?(slot: MenuBarCompactSlot, provider: String, account: String, quota: UsageQuota) {
        self.init(slot: slot, provider: provider, account: account, quotas: [quota])
    }

    /// The cell for one login's quotas. A used-up quota with a known future reset
    /// shows the time until that reset instead of "0". A used-up weekly quota wins
    /// over the primary quota, since nothing comes back before the week resets.
    init?(slot: MenuBarCompactSlot, provider: String, account: String, quotas: [UsageQuota], now: Date = Date()) {
        guard let quota = quotas.first else { return nil }
        if let weekly = quotas.first(where: { $0.quotaType == .weekly && Self.isUsedUp($0) }),
           let resetsAt = weekly.resetsAt, resetsAt > now,
           let countdown = Self.formatCountdown(seconds: resetsAt.timeIntervalSince(now)) {
            self.init(countdown: countdown, quota: weekly, slot: slot, provider: provider, account: account)
            return
        }
        guard let base = Self.reading(of: quota) else { return nil }
        if !quota.isBalance, base.whole == 0, let resetsAt = quota.resetsAt, resetsAt > now,
           let countdown = Self.formatCountdown(seconds: resetsAt.timeIntervalSince(now)) {
            self.init(countdown: countdown, quota: quota, slot: slot, provider: provider, account: account)
            return
        }
        let stale = quota.quotaType.quotaKey.lowercased().contains("(stale)")
        self.init(slot: slot, provider: provider, account: account, value: base.value,
                  reading: "\(base.reading) left\(stale ? " (stale)" : "")",
                  reset: quota.resetTimestampWithClock ?? quota.resetText)
    }

    private init(countdown: String, quota: UsageQuota, slot: MenuBarCompactSlot, provider: String, account: String) {
        let stale = quota.quotaType.quotaKey.lowercased().contains("(stale)")
        let reading = Self.reading(of: quota)?.reading ?? "0%"
        self.init(slot: slot, provider: provider, account: account, value: countdown,
                  reading: "\(reading) left\(stale ? " (stale)" : "") · resets in \(countdown)",
                  reset: quota.resetTimestampWithClock ?? quota.resetText,
                  isCountdown: true)
    }

    /// The displayed value and the precise reading of a quota, or nil when unreadable.
    private static func reading(of quota: UsageQuota) -> (value: String, reading: String, whole: Int?)? {
        if quota.isBalance {
            guard let amount = quota.dollarRemaining, amount.isFinite,
                  let formatted = quota.formattedDollarRemaining else { return nil }
            let value = amount.formatted(.number.precision(.fractionLength(0...2)).grouping(.never)
                .locale(Locale(identifier: "en_US_POSIX")))
            return (value, formatted, nil)
        }
        guard let percent = quota.percentLeft,
              let whole = Int(exactly: percent.rounded(.towardZero)) else { return nil }
        return (String(whole), percent == Double(whole) ? "\(whole)%" : "\(percent)%", whole)
    }

    /// A percentage quota whose displayed whole percentage is 0.
    private static func isUsedUp(_ quota: UsageQuota) -> Bool {
        guard !quota.isBalance, let whole = reading(of: quota)?.whole else { return false }
        return whole <= 0
    }

    /// Option B countdown: "45m" under an hour, "1:20" from 1 h to 23 h 59 m,
    /// "2d4h" (or "2d" on exact days) from 24 h. Rounds up to whole minutes,
    /// never below "1m". Nil when there is no future reset to count down to.
    public static func formatCountdown(seconds: TimeInterval) -> String? {
        guard seconds > 0, seconds.isFinite else { return nil }
        let totalMinutes = max(1, Int((seconds / 60).rounded(.up)))
        if totalMinutes >= 24 * 60 {
            let days = totalMinutes / (24 * 60)
            let remHours = (totalMinutes % (24 * 60)) / 60
            return remHours > 0 ? "\(days)d\(remHours)h" : "\(days)d"
        }
        if totalMinutes >= 60 {
            return String(format: "%d:%02d", totalMinutes / 60, totalMinutes % 60)
        }
        return "\(totalMinutes)m"
    }

    init(slot: MenuBarCompactSlot, provider: String, account: String, value: String? = nil,
         reading: String, reset: String? = nil, isCountdown: Bool = false) {
        providerId = slot.providerId
        self.isCountdown = isCountdown
        self.value = value
        detail = [slot.label, provider, account, reading, reset ?? "Reset time unavailable"]
            .map { $0.split(whereSeparator: \.isNewline).joined(separator: " ") }
            .joined(separator: " · ")
    }
}

@MainActor
extension QuotaMonitor {
    /// Background refresh and status export watch enabled products and explicit pins.
    public func menuBarWatchedLogins(slots: [MenuBarCompactSlot]) -> [Account] {
        let pinned = Set(slots.map(\.providerId))
        return providers.all
            .filter { $0.isEnabled || pinned.contains($0.id) }
            .flatMap { $0.accounts.unpaused }
    }

    /// The compact layout's cells, one per slot, in slot order.
    public func compactMenuBarCells(slots: [MenuBarCompactSlot]) -> [MenuBarCompactCell] {
        let watched = menuBarWatchedLogins(slots: slots)
        let loginIds = Self.resolveCompactSlots(slots, lineup: watched.map {
            (id: $0.id, providerId: $0.providerId, names: [$0.accountEmail, $0.displayName].compactMap { $0?.lowercased() })
        })
        let logins = Dictionary(uniqueKeysWithValues: watched.map { ($0.id, $0) })
        let cells: [MenuBarCompactCell] = zip(slots, loginIds).map { slot, loginId in
            let providerName = providers.provider(id: slot.providerId)?.name ?? slot.providerId
            guard let loginId, let login = logins[loginId], !login.needsSetup else {
                return MenuBarCompactCell(slot: slot, provider: providerName, account: "not signed in",
                                          reading: "No quota reading")
            }
            let name = login.accountEmail ?? login.displayName
            guard let quotas = usage(of: login)?.quotas, let quota = quotas.first else {
                return MenuBarCompactCell(slot: slot, provider: providerName, account: name, reading: "No quota reading")
            }
            if quota.quotaType.quotaKey.lowercased().contains("(unknown)") {
                return MenuBarCompactCell(slot: slot, provider: providerName, account: name, reading: "Usage unknown")
            }
            return MenuBarCompactCell(slot: slot, provider: providerName, account: name, quotas: quotas)
                ?? MenuBarCompactCell(slot: slot, provider: providerName, account: name, reading: "No quota reading")
        }
        return MenuBarCompactCell.assigningBadges(to: cells.indices.map { index in
            let cell = cells[index]
            guard cell.value != nil, let id = loginIds[index], let login = logins[id] else {
                return (cell, nil, nil)
            }
            let suggestion = MenuBarCompactCell.suggestedBadge(
                folder: login.folder?.url.lastPathComponent, email: login.accountEmail, label: login.label
            )
            return (cell, slots[index].badge, suggestion)
        })
    }

    /// Which lineup id each slot shows, or nil. Slots naming an account claim theirs
    /// first; then each slot without an account takes its product's next unclaimed
    /// login. A slot naming an account that isn't signed in stays nil.
    nonisolated static func resolveCompactSlots(
        _ slots: [MenuBarCompactSlot],
        lineup: [(id: String, providerId: String, names: [String])]
    ) -> [String?] {
        var claimed = Set<String>()
        var result = [String?](repeating: nil, count: slots.count)
        for (index, slot) in slots.enumerated() where !slot.account.isEmpty {
            let wanted = slot.account.lowercased()
            if let login = lineup.first(where: {
                $0.providerId == slot.providerId && !claimed.contains($0.id) && ($0.id.lowercased() == wanted || $0.names.contains(wanted))
            }) {
                claimed.insert(login.id)
                result[index] = login.id
            }
        }
        for (index, slot) in slots.enumerated() where result[index] == nil && slot.account.isEmpty {
            if let login = lineup.first(where: { $0.providerId == slot.providerId && !claimed.contains($0.id) }) {
                claimed.insert(login.id)
                result[index] = login.id
            }
        }
        return result
    }
}

import Foundation
import Monitoring
import Providers

/// One login of the lineup as the compact slot sync sees it.
public struct MenuBarSlotLogin: Sendable, Equatable {
    /// The lineup id: `codex` for the default login, `codex.<account>` for an added one.
    public let id: String
    public let providerId: String
    /// The product's name, for the label of a slot made for it.
    public let productName: String
    public let email: String?
    public let displayName: String
    /// Signed in, enabled, unpaused, and with a real quota reading.
    public let isEligible: Bool

    public init(id: String, providerId: String, productName: String, email: String?, displayName: String,
                isEligible: Bool) {
        self.id = id
        self.providerId = providerId
        self.productName = productName
        self.email = email
        self.displayName = displayName
        self.isEligible = isEligible
    }

    /// What a slot's `account` is matched against, lowercased.
    var names: [String] { [email, displayName].compactMap { $0?.lowercased() } }
}

/// Keeps the compact menu bar showing every signed-in login with a reading:
/// a login not shown yet gets a slot at the end, unless the person removed it.
/// It never moves, renames or removes a slot the person has.
public enum MenuBarSlotAutoSync {
    /// Short labels for products whose name doesn't shorten well.
    static let shortLabels: [String: String] = [
        "claude": "C", "codex": "X", "deepseek": "DS", "ext-grok-bot": "Grok",
        "antigravity": "AG", "gemini": "Gem", "kimi": "Kimi",
    ]

    /// The slots with every eligible, undismissed login that no slot shows appended,
    /// in lineup order. An empty slot list is the standard layout and stays empty.
    public static func synced(
        slots: [MenuBarCompactSlot], dismissed: [String], lineup: [MenuBarSlotLogin]
    ) -> [MenuBarCompactSlot] {
        guard !slots.isEmpty else { return slots }
        let shown = Set(resolve(slots, lineup: lineup).compactMap { $0 })
        let dismissedKeys = Set(dismissed.map { $0.lowercased() })
        let added = lineup.filter { login in
            login.isEligible && !shown.contains(login.id)
                && keys(for: login).allSatisfy { !dismissedKeys.contains($0) }
        }
        return slots + added.map(slot(for:))
    }

    /// The dismissal a removed slot leaves: the login the bar stops showing
    /// (an automatic slot may take over the one the removed slot showed),
    /// else the account the slot named. Nil for an automatic slot that showed nothing.
    public static func dismissal(
        ofSlotAt index: Int, in slots: [MenuBarCompactSlot], lineup: [MenuBarSlotLogin]
    ) -> String? {
        guard slots.indices.contains(index) else { return nil }
        let slot = slots[index]
        var remaining = slots
        remaining.remove(at: index)
        let before = Set(resolve(slots, lineup: lineup).compactMap { $0 })
        let after = Set(resolve(remaining, lineup: lineup).compactMap { $0 })
        if let gone = lineup.first(where: { before.contains($0.id) && !after.contains($0.id) }) {
            return key(providerId: gone.providerId, login: gone.id)
        }
        return slot.account.isEmpty ? nil : key(providerId: slot.providerId, login: slot.account)
    }

    /// The dismissed list after the person saved `slots`: the new dismissals
    /// added, and any login the slots show again no longer dismissed.
    public static func dismissed(
        _ existing: [String], adding removed: [String], keeping slots: [MenuBarCompactSlot],
        lineup: [MenuBarSlotLogin]
    ) -> [String] {
        let resolved = resolve(slots, lineup: lineup)
        let shownKeys = Set(lineup.filter { resolved.contains($0.id) }.flatMap(keys(for:)))
            .union(slots.filter { !$0.account.isEmpty }.map { key(providerId: $0.providerId, login: $0.account) })
        var seen = Set<String>()
        return (existing + removed).filter { entry in
            let lowered = entry.lowercased()
            return !shownKeys.contains(lowered) && seen.insert(lowered).inserted
        }
    }

    /// The slots and dismissals once a login is deleted: slots naming it go,
    /// and so does its dismissal, so a login added again later shows up again.
    public static func forgetting(
        loginId: String, providerId: String, names: [String],
        slots: [MenuBarCompactSlot], dismissed: [String]
    ) -> (slots: [MenuBarCompactSlot], dismissed: [String]) {
        let wanted = Set(([loginId] + names).map { $0.lowercased() }.filter { !$0.isEmpty })
        let forgotten = Set(wanted.map { key(providerId: providerId, login: $0) })
        return (
            slots.filter { $0.providerId != providerId || !wanted.contains($0.account.lowercased()) },
            dismissed.filter { !forgotten.contains($0.lowercased()) }
        )
    }

    /// `<providerId>|<login id or email>`, lowercased.
    public static func key(providerId: String, login: String) -> String {
        "\(providerId)|\(login)".lowercased()
    }

    /// Its id, email and given name. Never the product's name, which every
    /// unnamed login of the product shares.
    static func keys(for login: MenuBarSlotLogin) -> [String] {
        let product = login.productName.lowercased()
        return ([login.id.lowercased()] + login.names.filter { $0 != product })
            .map { key(providerId: login.providerId, login: $0) }
    }

    static func slot(for login: MenuBarSlotLogin) -> MenuBarCompactSlot {
        let email = login.email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let label = shortLabels[login.providerId] ?? String(login.productName.prefix(4))
        return MenuBarCompactSlot(label: label.isEmpty ? String(login.providerId.prefix(4)) : label,
                                  providerId: login.providerId,
                                  account: email.isEmpty ? login.id : email)
    }

    private static func resolve(_ slots: [MenuBarCompactSlot], lineup: [MenuBarSlotLogin]) -> [String?] {
        QuotaMonitor.resolveCompactSlots(slots, lineup: lineup.map { (id: $0.id, providerId: $0.providerId, names: $0.names) })
    }
}

@MainActor
extension QuotaMonitor {
    /// The logins the compact slot sync weighs: every watched login, each
    /// eligible when its product is on and it has a real quota reading.
    public func menuBarSlotLogins(slots: [MenuBarCompactSlot]) -> [MenuBarSlotLogin] {
        let enabled = Set(lineup.map(\.id))
        return menuBarWatchedLogins(slots: slots).map { login in
            MenuBarSlotLogin(
                id: login.id, providerId: login.providerId,
                productName: providers.provider(id: login.providerId)?.name ?? login.providerId,
                email: login.accountEmail, displayName: login.displayName,
                isEligible: enabled.contains(login.id) && !login.isPaused && hasRealReading(login)
            )
        }
    }

    /// Signed in, with at least one quota, and not an "(unknown)" placeholder.
    private func hasRealReading(_ login: Account) -> Bool {
        guard !login.needsSetup, let quota = usage(of: login)?.quotas.first else { return false }
        return !quota.quotaType.quotaKey.lowercased().contains("(unknown)")
    }
}

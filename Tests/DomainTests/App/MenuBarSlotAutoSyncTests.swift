import Testing
@testable import Domain

@Suite
struct MenuBarSlotAutoSyncTests {
    private func login(
        _ id: String, _ providerId: String, email: String? = nil, name: String? = nil,
        product: String? = nil, eligible: Bool = true
    ) -> MenuBarSlotLogin {
        MenuBarSlotLogin(id: id, providerId: providerId, productName: product ?? providerId.capitalized,
                         email: email, displayName: name ?? email ?? (product ?? providerId.capitalized),
                         isEligible: eligible)
    }

    /// The slots on the reference Mac, Antigravity placed after Grok and before DeepSeek.
    private let customSlots: [MenuBarCompactSlot] = [
        .init(label: "C1", providerId: "claude", account: "me@gmail.com"),
        .init(label: "C2", providerId: "claude", account: "me@graduate.utm.my"),
        .init(label: "X1", providerId: "codex", account: "codex"),
        .init(label: "X2", providerId: "codex", account: "codex.work"),
        .init(label: "Grok", providerId: "ext-grok-bot"),
        .init(label: "AG", providerId: "antigravity", account: "me@gmail.com"),
        .init(label: "DS", providerId: "deepseek"),
    ]

    private var customLineup: [MenuBarSlotLogin] {
        [
            login("claude", "claude", email: "me@gmail.com"),
            login("claude.utm", "claude", email: "me@graduate.utm.my"),
            login("codex", "codex", email: "x@gmail.com"),
            login("codex.work", "codex", email: "x@work.example"),
            login("ext-grok-bot", "ext-grok-bot", product: "Grok Bot"),
            login("antigravity", "antigravity", eligible: false),
            login("antigravity.me", "antigravity", email: "me@gmail.com"),
            login("gemini", "gemini", eligible: false),
            login("deepseek", "deepseek"),
        ]
    }

    @Test
    func `should add a new signed in account at the end of the compact slots`() {
        let slots: [MenuBarCompactSlot] = [.init(label: "C", providerId: "claude")]
        let lineup = [
            login("claude", "claude", email: "me@example.com"),
            login("kimi", "kimi", email: "k@example.com"),
            login("antigravity.ai", "antigravity", email: "ag@example.com", product: "Antigravity"),
        ]

        let synced = MenuBarSlotAutoSync.synced(slots: slots, dismissed: [], lineup: lineup)

        #expect(synced == slots + [
            .init(label: "Kimi", providerId: "kimi", account: "k@example.com"),
            .init(label: "AG", providerId: "antigravity", account: "ag@example.com"),
        ])
    }

    @Test
    func `should pin a new account without an email to its lineup id and label it by its product`() {
        let slots: [MenuBarCompactSlot] = [.init(label: "C", providerId: "claude")]
        let lineup = [login("claude", "claude"), login("ext-weather.home", "ext-weather", product: "Weather API")]

        let synced = MenuBarSlotAutoSync.synced(slots: slots, dismissed: [], lineup: lineup)

        #expect(synced.last == .init(label: "Weat", providerId: "ext-weather", account: "ext-weather.home"))
    }

    @Test
    func `should not add accounts that need setup are not signed in or show usage unknown`() {
        let slots: [MenuBarCompactSlot] = [.init(label: "C", providerId: "claude")]
        let lineup = [
            login("claude", "claude"),
            login("antigravity", "antigravity", eligible: false),
            login("gemini", "gemini", eligible: false),
            login("kimi", "kimi", email: "k@example.com", eligible: false),
        ]

        #expect(MenuBarSlotAutoSync.synced(slots: slots, dismissed: [], lineup: lineup) == slots)
    }

    @Test
    func `should not add back an account the person removed from the menu bar`() {
        let slots: [MenuBarCompactSlot] = [.init(label: "C", providerId: "claude")]
        let lineup = [
            login("claude", "claude"),
            login("kimi", "kimi", email: "k@example.com"),
            login("deepseek.work", "deepseek", email: "ds@example.com"),
        ]

        let synced = MenuBarSlotAutoSync.synced(
            slots: slots, dismissed: ["kimi|kimi", "DeepSeek|DS@Example.com"], lineup: lineup
        )

        #expect(synced == slots)
    }

    @Test
    func `should still add an unnamed account when another unnamed account of its product was removed`() {
        let slots: [MenuBarCompactSlot] = [.init(label: "C", providerId: "claude")]
        let lineup = [login("claude", "claude"), login("codex", "codex"), login("codex.work", "codex")]

        let synced = MenuBarSlotAutoSync.synced(slots: slots, dismissed: ["codex|codex"], lineup: lineup)

        #expect(synced == slots + [.init(label: "X", providerId: "codex", account: "codex.work")])
    }

    @Test
    func `should count an account an automatic slot already shows as being in the menu bar`() {
        let slots: [MenuBarCompactSlot] = [
            .init(label: "X", providerId: "codex"),
            .init(label: "W", providerId: "codex", account: "w@example.com"),
        ]
        let lineup = [
            login("codex.work", "codex", email: "w@example.com"),
            login("codex", "codex", email: "home@example.com"),
            login("codex.other", "codex", email: "o@example.com"),
        ]

        let synced = MenuBarSlotAutoSync.synced(slots: slots, dismissed: [], lineup: lineup)

        // The named slot claims the work login; the automatic one takes the default.
        #expect(synced == slots + [.init(label: "X", providerId: "codex", account: "o@example.com")])
    }

    @Test
    func `should keep the person's slot order with Antigravity between Grok and DeepSeek`() {
        let lineup = customLineup + [login("kimi", "kimi", email: "k@example.com")]

        let synced = MenuBarSlotAutoSync.synced(slots: customSlots, dismissed: [], lineup: lineup)

        #expect(Array(synced.prefix(customSlots.count)) == customSlots)
        #expect(synced.map(\.label) == ["C1", "C2", "X1", "X2", "Grok", "AG", "DS", "Kimi"])
    }

    @Test
    func `should leave the person's slots alone when every account is already shown`() {
        #expect(MenuBarSlotAutoSync.synced(slots: customSlots, dismissed: [], lineup: customLineup) == customSlots)
    }

    @Test
    func `should add a signed in Antigravity account after DeepSeek when it has no slot yet`() {
        let withoutAntigravity = customSlots.filter { $0.providerId != "antigravity" }

        let synced = MenuBarSlotAutoSync.synced(slots: withoutAntigravity, dismissed: [], lineup: customLineup)

        #expect(synced.map(\.label) == ["C1", "C2", "X1", "X2", "Grok", "DS", "AG"])
        #expect(synced.last?.account == "me@gmail.com")
    }

    @Test
    func `should keep the standard menu bar when compact slots are off`() {
        let lineup = [login("claude", "claude"), login("kimi", "kimi")]

        #expect(MenuBarSlotAutoSync.synced(slots: [], dismissed: [], lineup: lineup).isEmpty)
    }

    @Test
    func `should add nothing more when synced twice`() {
        let slots: [MenuBarCompactSlot] = [.init(label: "X", providerId: "codex")]
        let lineup = [
            login("codex", "codex"),
            login("codex.work", "codex"),
            login("kimi", "kimi", email: "k@example.com"),
            login("gemini.me", "gemini", email: "g@example.com"),
        ]

        let once = MenuBarSlotAutoSync.synced(slots: slots, dismissed: [], lineup: lineup)
        let twice = MenuBarSlotAutoSync.synced(slots: once, dismissed: [], lineup: lineup)

        #expect(once.count == 4)
        #expect(twice == once)
    }

    @Test
    func `should dismiss the account a removed slot showed`() {
        let dismissal = MenuBarSlotAutoSync.dismissal(ofSlotAt: 5, in: customSlots, lineup: customLineup)

        #expect(dismissal == "antigravity|antigravity.me")
        var remaining = customSlots
        remaining.remove(at: 5)
        #expect(MenuBarSlotAutoSync.synced(slots: remaining, dismissed: [dismissal!], lineup: customLineup)
                == remaining)
    }

    @Test
    func `should dismiss the account the bar stops showing when an automatic slot takes over`() {
        let slots: [MenuBarCompactSlot] = [
            .init(label: "C", providerId: "claude"),
            .init(label: "C", providerId: "claude"),
        ]
        let lineup = [login("claude", "claude"), login("claude.utm", "claude")]

        let dismissal = MenuBarSlotAutoSync.dismissal(ofSlotAt: 0, in: slots, lineup: lineup)

        #expect(dismissal == "claude|claude.utm")
        #expect(MenuBarSlotAutoSync.synced(slots: [slots[1]], dismissed: [dismissal!], lineup: lineup) == [slots[1]])
    }

    @Test
    func `should dismiss the named account when the removed slot showed nothing`() {
        let slots: [MenuBarCompactSlot] = [.init(label: "K", providerId: "kimi", account: "K@Example.com")]

        #expect(MenuBarSlotAutoSync.dismissal(ofSlotAt: 0, in: slots, lineup: []) == "kimi|k@example.com")
        #expect(MenuBarSlotAutoSync.dismissal(ofSlotAt: 0, in: [.init(label: "K", providerId: "kimi")], lineup: []) == nil)
    }

    @Test
    func `should forget a dismissal once the person adds the account back`() {
        let slots: [MenuBarCompactSlot] = [.init(label: "K", providerId: "kimi", account: "kimi.me")]
        let lineup = [login("kimi.me", "kimi", email: "k@example.com"), login("deepseek", "deepseek")]

        let dismissed = MenuBarSlotAutoSync.dismissed(
            ["kimi|k@example.com"], adding: ["deepseek|deepseek", "Deepseek|deepseek"], keeping: slots, lineup: lineup
        )

        #expect(dismissed == ["deepseek|deepseek"])
    }

    @Test
    func `should remove a deleted account's slots and dismissal but keep the rest`() {
        let slots: [MenuBarCompactSlot] = [
            .init(label: "C", providerId: "claude"),
            .init(label: "K1", providerId: "kimi", account: "K@Example.com"),
            .init(label: "K2", providerId: "kimi", account: "kimi.me"),
            .init(label: "K3", providerId: "kimi", account: "kimi.other"),
            .init(label: "C2", providerId: "claude", account: "k@example.com"),
        ]

        let result = MenuBarSlotAutoSync.forgetting(
            loginId: "kimi.me", providerId: "kimi", names: ["k@example.com"],
            slots: slots, dismissed: ["kimi|k@example.com", "kimi|kimi.other", "claude|k@example.com"]
        )

        #expect(result.slots.map(\.label) == ["C", "K3", "C2"])
        #expect(result.dismissed == ["kimi|kimi.other", "claude|k@example.com"])
    }
}

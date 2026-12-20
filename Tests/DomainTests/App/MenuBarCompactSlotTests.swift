import Foundation
import Quotas
import Testing
@testable import Domain

@Suite
struct MenuBarCompactSlotTests {
    @Test
    func `should hide the account badge when only one slot for a provider has a reading`() {
        let slot = MenuBarCompactSlot(label: "Personal", providerId: "example")
        let visible = MenuBarCompactCell(slot: slot, provider: "Example", account: "Personal", value: "42", reading: "42% left")
        let hidden = MenuBarCompactCell(slot: slot, provider: "Example", account: "Work", reading: "No quota reading")

        let cells = MenuBarCompactCell.assigningBadges(to: [(visible, "p", "g"), (hidden, nil, "u")])

        #expect(cells.map(\.badge) == [nil, nil])
    }

    @Test
    func `should distinguish visible accounts using overrides metadata and position`() {
        let slot = MenuBarCompactSlot(label: "Example", providerId: "example")
        let cell = MenuBarCompactCell(slot: slot, provider: "Example", account: "Account", value: "42", reading: "42% left")
        let gmail = MenuBarCompactCell.suggestedBadge(folder: nil, email: "sample@gmail.com", label: "Personal")
        let utm = MenuBarCompactCell.suggestedBadge(folder: "team-utm", email: "sample@gmail.com", label: "Work")
        let atlas = MenuBarCompactCell.suggestedBadge(folder: nil, email: "sample@atlas.example", label: "Work")
        let acme = MenuBarCompactCell.suggestedBadge(folder: nil, email: nil, label: "Acme")

        let cells = MenuBarCompactCell.assigningBadges(to: [
            (cell, nil, gmail), (cell, nil, utm), (cell, nil, atlas), (cell, nil, acme), (cell, "w", nil),
        ])

        #expect(cells.map(\.badge) == ["g", "u", "3", "4", "w"])
    }

    @Test
    func `should show whole percentages and keep the precise reading on hover`() throws {
        let slot = MenuBarCompactSlot(label: "Example", providerId: "example")
        let quota = UsageQuota(percentRemaining: 99.5, quotaType: .session, providerId: "example")
        let cell = try #require(MenuBarCompactCell(slot: slot, provider: "Example", account: "Personal", quota: quota))

        #expect(cell.value == "99")
        #expect(cell.detail.contains("99.5% left"))
    }

    @Test
    func `should show a balance as a bare number and name its currency on hover`() throws {
        let slot = MenuBarCompactSlot(label: "Example", providerId: "example")
        let quota = UsageQuota(percentRemaining: 100, quotaType: .session, providerId: "example", dollarRemaining: 4.25)
        let cell = try #require(MenuBarCompactCell(slot: slot, provider: "Example", account: "Personal", quota: quota))

        #expect(cell.value == "4.25")
        #expect(cell.detail.contains("$4.25 left"))
    }

    @Test
    func `should reserve named logins before assigning automatic slots`() {
        let slots: [MenuBarCompactSlot] = [
            .init(label: "First", providerId: "example"),
            .init(label: "Work", providerId: "example", account: "WORK@EXAMPLE.COM"),
            .init(label: "Personal", providerId: "example", account: "example.personal"),
            .init(label: "Missing", providerId: "example", account: "missing@example.com"),
            .init(label: "Extra", providerId: "example"),
        ]
        let logins = [
            (id: "example.work", providerId: "example", names: ["work@example.com"]),
            (id: "example.personal", providerId: "example", names: ["personal@example.com"]),
            (id: "example.other", providerId: "example", names: ["other@example.com"]),
        ]

        #expect(QuotaMonitor.resolveCompactSlots(slots, lineup: logins)
                == ["example.other", "example.work", "example.personal", nil, nil])
    }

    // MARK: - Zero-quota reset countdown (Option B)

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let slot = MenuBarCompactSlot(label: "Example", providerId: "example")

    private func quota(
        _ percent: Double, _ type: QuotaType = .session, resetsIn seconds: TimeInterval? = nil
    ) -> UsageQuota {
        UsageQuota(percentRemaining: percent, quotaType: type, providerId: "example",
                   resetsAt: seconds.map { Self.now.addingTimeInterval($0) })
    }

    private func cell(_ quotas: [UsageQuota]) throws -> MenuBarCompactCell {
        try #require(MenuBarCompactCell(slot: slot, provider: "Example", account: "Personal",
                                        quotas: quotas, now: Self.now))
    }

    @Test(arguments: [
        (45.0 * 60, "45m"), (60.0, "1m"), (20.0, "1m"),
        (80.0 * 60, "1:20"), (18.5 * 3600, "18:30"), (65.0 * 60, "1:05"), (3600.0, "1:00"),
        ((2 * 24 + 4) * 3600.0, "2d4h"), (48.0 * 3600, "2d"), (24.0 * 3600, "1d"),
    ])
    func `should format the reset countdown in the short Option B style`(_ seconds: TimeInterval, _ expected: String) {
        #expect(MenuBarCompactCell.formatCountdown(seconds: seconds) == expected)
    }

    @Test
    func `should not format a countdown without a future reset`() {
        #expect(MenuBarCompactCell.formatCountdown(seconds: 0) == nil)
        #expect(MenuBarCompactCell.formatCountdown(seconds: -30) == nil)
        #expect(MenuBarCompactCell.formatCountdown(seconds: .infinity) == nil)
    }

    @Test
    func `should count down to the session reset when the five hour quota is used up`() throws {
        let c = try cell([quota(0, resetsIn: 80 * 60)])
        #expect(c.value == "1:20")
        #expect(c.isCountdown)
        #expect(c.detail.contains("0% left"))
    }

    @Test
    func `should count down in minutes under an hour`() throws {
        let c = try cell([quota(0.4, resetsIn: 45 * 60)])
        #expect(c.value == "45m")
        #expect(c.isCountdown)
    }

    @Test
    func `should prefer a used up weekly quota over a five hour quota that still has room`() throws {
        let c = try cell([quota(35, resetsIn: 2 * 3600), quota(0, .weekly, resetsIn: (2 * 24 + 4) * 3600)])
        #expect(c.value == "2d4h")
        #expect(c.isCountdown)
    }

    @Test
    func `should prefer a used up weekly quota over a used up five hour quota`() throws {
        let c = try cell([quota(0, resetsIn: 30 * 60), quota(0, .weekly, resetsIn: 50 * 3600)])
        #expect(c.value == "2d2h")
        #expect(c.isCountdown)
    }

    @Test
    func `should ignore a weekly quota that still has room`() throws {
        let c = try cell([quota(0, resetsIn: 30 * 60), quota(12, .weekly, resetsIn: 50 * 3600)])
        #expect(c.value == "30m")
        #expect(c.isCountdown)
    }

    @Test
    func `should keep the percentage and draw no countdown dot while quota remains`() throws {
        let c = try cell([quota(42, resetsIn: 3600), quota(80, .weekly, resetsIn: 3 * 24 * 3600)])
        #expect(c.value == "42")
        #expect(!c.isCountdown)
    }

    @Test
    func `should fall back to zero without a countdown when the reset time is missing or past`() throws {
        let missing = try cell([quota(0)])
        #expect(missing.value == "0")
        #expect(!missing.isCountdown)

        let past = try cell([quota(0, resetsIn: -60), quota(0, .weekly, resetsIn: -60)])
        #expect(past.value == "0")
        #expect(!past.isCountdown)
    }

    @Test
    func `should fall back to the five hour countdown when the used up weekly reset is unknown`() throws {
        let c = try cell([quota(0, resetsIn: 90 * 60), quota(0, .weekly)])
        #expect(c.value == "1:30")
        #expect(c.isCountdown)
    }

    @Test
    func `should never count down a money balance`() throws {
        let balance = UsageQuota(percentRemaining: 100, quotaType: .session, providerId: "example",
                                 resetsAt: Self.now.addingTimeInterval(3600), dollarRemaining: 0)
        let c = try cell([balance])
        #expect(c.value == "0")
        #expect(!c.isCountdown)
    }
}

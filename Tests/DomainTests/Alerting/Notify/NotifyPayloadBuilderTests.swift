import Testing
import Foundation
@testable import Domain

@Suite
struct NotifyPayloadBuilderTests {
    private let builder = NotifyPayloadBuilder()

    /// The status colors as the gateway receives them, named here so an
    /// expectation reads as a color rather than as six hex digits.
    private let healthyTint = "#59EBAD"
    private let warningTint = "#FAB859"
    private let criticalTint = "#FA6B85"

    private func reading(
        _ percentRemaining: Double,
        provider: String = "claude",
        name: String = "Claude",
        product: String? = nil,
        identity: String? = nil,
        accountLabel: String? = nil,
        quotaType: QuotaType = .session,
        resetsAt: Date? = nil,
        dollarRemaining: Decimal? = nil,
        statesWindow: Bool = true
    ) -> NotifyQuotaReading {
        NotifyQuotaReading(
            providerId: provider,
            providerName: name,
            productId: product,
            accountIdentity: identity,
            accountLabel: accountLabel,
            quota: UsageQuota(
                percentRemaining: percentRemaining,
                quotaType: quotaType,
                providerId: provider,
                resetsAt: resetsAt,
                // Providers state their window; a label prints it only then.
                windowDuration: statesWindow ? quotaType.conventionalWindow.seconds : nil,
                dollarRemaining: dollarRemaining
            )
        )
    }

    // MARK: - Nothing to say

    @Test
    func `should send the phone nothing when no quota is known`() {
        let payload = builder.payload(readings: [])

        #expect(payload == .empty)
        #expect(payload.isEmpty)
        #expect(payload.tile == nil)
        #expect(payload.gauge == nil)
    }

    // MARK: - Primary quotas

    @Test
    func `should lead the tile with the most severe primary quota, in its color`() {
        // Given one window of each severity, from three different providers
        let readings = [
            reading(80, provider: "claude", name: "Claude", quotaType: .weekly),
            reading(35, provider: "codex", name: "Codex"),
            reading(8, provider: "gemini", name: "Gemini"),
        ]

        // When
        let payload = builder.payload(readings: readings)

        #expect(payload.tile?.tintHex == criticalTint)
        #expect(payload.tile?.metrics.map(\.label) == ["Claude", "Codex", "Gemini"])
    }

    @Test
    func `should show each reporting account once in lineup order`() {
        let payload = builder.payload(readings: [
            reading(80, identity: "work@example.test"),
            reading(20, identity: "work@example.test", quotaType: .weekly),
            reading(90, provider: "claude.alt", product: "claude", identity: "WORK@example.test"),
            reading(60, provider: "codex", name: "Codex", identity: "home@example.test"),
            reading(35, provider: "codex.alt", name: "Codex", product: "codex", identity: "work@example.test"),
            reading(75, provider: "deepseek", name: "DeepSeek"),
            reading(90, provider: "grok", name: "Grok"),
        ])

        #expect(payload.tile?.metrics.map(\.label) == ["Claude", "Codex home", "Codex work", "DeepSeek", "Grok"])
        #expect(payload.tile?.metrics.map(\.value) == ["80", "60", "35", "75", "90"])
        #expect(payload.tile == payload.screenTile)
    }

    @Test
    func `should keep the account order and labels as its quota levels change`() {
        let second = reading(35, provider: "claude.alt", product: "claude", accountLabel: "work")
        let earlier = builder.payload(readings: [
            reading(5), reading(75, quotaType: .weekly), second,
        ])
        let later = builder.payload(readings: [
            reading(75), reading(40, quotaType: .weekly), second,
        ])

        #expect(earlier.tile?.metrics.map(\.label) == ["Claude", "Claude work"])
        #expect(later.tile?.metrics.map(\.label) == earlier.tile?.metrics.map(\.label))
        #expect(later.tile?.metrics.map(\.value) == ["75", "35"])
    }

    @Test
    func `should show the session value and color when the weekly quota is critical`() {
        let payload = builder.payload(readings: [
            reading(3, quotaType: .weekly),
            reading(80),
        ])

        #expect(payload.tile?.metrics.first?.value == "80")
        #expect(payload.tile?.metrics.first?.unit == "%")
        #expect(payload.tile?.metrics.first?.tintHex == healthyTint)
    }

    @Test
    func `should show the first reported quota when an account has no session window`() {
        let payload = builder.payload(readings: [
            reading(55, quotaType: .weekly),
            reading(3, quotaType: .modelSpecific("other")),
        ])

        #expect(payload.tile?.metrics.first?.value == "55")
        #expect(payload.tile?.tintHex == healthyTint)
        #expect(payload.gauge?.detail == "Claude 7d")
    }

    @Test
    func `should keep labels distinct when names and short identifiers collide`() throws {
        let name = String(repeating: "Long product ", count: 30)
        let sharedLocalPart = String(repeating: "x", count: 32)
        let readings = [
            reading(30, name: name, identity: "\(sharedLocalPart)@one.example"),
            reading(31, provider: "claude.other", name: name, product: "claude", identity: "\(sharedLocalPart)@two.example"),
            reading(32, provider: "different", name: name),
        ]
        let payload = builder.payload(readings: readings)
        let labels = try #require(payload.tile?.metrics.map(\.label))

        #expect(Set(labels).count == 3)
        #expect(labels.allSatisfy { !$0.contains("@") && $0.count <= NotifyLimits.metricLabelLength })
        #expect((payload.tile?.body?.count ?? 0) <= NotifyLimits.bodyLength)
        #expect(payload == builder.payload(readings: readings))
    }

    @Test
    func `should keep the first six accounts and ignore an omitted account's lower weekly quota`() throws {
        let readings = (1...8).flatMap { index in
            let id = "example.\(index)"
            return [
                reading(55, provider: id, name: "Example", product: "example"),
                reading(index == 8 ? 3 : 45, provider: id, name: "Example", product: "example", quotaType: .weekly),
            ]
        }
        let tile = try #require(builder.payload(readings: readings).tile)

        #expect(tile.metrics.map(\.label) == (1...6).map { "Example \($0)" })
        #expect(tile.metrics.map(\.value) == Array(repeating: "55", count: 6))
        #expect(tile.tintHex == healthyTint)
        #expect(tile.progress == 55)
    }

    @Test
    func `should let an account beyond the first six set the accent when its primary quota is lowest`() {
        let readings = (1...7).map { index in
            reading(index == 7 ? 3 : 55, provider: "example.\(index)", name: "Example", product: "example")
        }
        let payload = builder.payload(readings: readings)

        #expect(payload.tile?.metrics.map(\.value) == Array(repeating: "55", count: 6))
        #expect(payload.tile?.tintHex == criticalTint)
        #expect(payload.tile?.progress == 3)
        #expect(payload.gauge?.value == "3")
    }

    // MARK: - The bar

    @Test
    func `should fill the tile's bar from the lowest primary percentage`() {
        let payload = builder.payload(readings: [
            reading(10, quotaType: .weekly),
            reading(45, quotaType: .session),
            reading(60, provider: "codex", name: "Codex"),
        ])

        #expect(payload.tile?.progress == 45)
    }

    @Test
    func `should keep the bar from the next percentage window when a dollar balance leads the tile`() {
        // Given a nearly spent credit balance as the worst reading
        let readings = [
            reading(
                5,
                provider: "ampcode",
                name: "Amp Code",
                quotaType: .modelSpecific("credits"),
                dollarRemaining: Decimal(string: "2.10")
            ),
            reading(35, quotaType: .weekly),
            reading(70),
        ]

        // When
        let payload = builder.payload(readings: readings)

        // Then the balance leads, and the bar falls through to the window that
        // actually has a percentage to draw
        #expect(payload.tile?.tintHex == criticalTint)
        #expect(payload.tile?.metrics.first?.value == "$2.10")
        #expect(payload.tile?.progress == 70)
    }

    // MARK: - Numbers

    @Test
    func `should show the percentage left, not the percentage used`() {
        let payload = builder.payload(readings: [reading(42)])

        #expect(payload.tile?.metrics.first?.value == "42")
        #expect(payload.tile?.metrics.first?.unit == "%")
        #expect(payload.gauge?.value == "42")
    }

    @Test
    func `should show the only reported window when it is a dollar balance`() {
        let payload = builder.payload(readings: [
            reading(
                60,
                provider: "deepseek",
                name: "DeepSeek",
                quotaType: .modelSpecific("credits"),
                dollarRemaining: Decimal(string: "2.10")
            ),
        ])

        #expect(payload.tile?.metrics.first?.value == "$2.10")
        #expect(payload.tile?.metrics.first?.unit == nil)
        #expect(payload.tile?.progress == nil)
        #expect(payload.gauge?.value == "$2.10")
        #expect(payload.gauge?.unit == nil)
        #expect(payload.gauge?.progress == nil)
    }

    // MARK: - The gauge

    @Test
    func `should show the window the person pinned on the widget gauge`() {
        // Given a worse window than the one the user pinned
        let readings = [
            reading(8, provider: "claude", name: "Claude"),
            reading(55, provider: "codex", name: "Codex"),
            reading(70, provider: "codex", name: "Codex", quotaType: .weekly),
        ]

        // When
        let payload = builder.payload(
            readings: readings,
            gaugeSelection: NotifyGaugeSelection(providerId: "codex", quotaKey: "weekly")
        )

        // Then the pinned window is what the widget draws
        #expect(payload.gauge?.value == "70")
        #expect(payload.gauge?.progress == 70)
        #expect(payload.gauge?.tintHex == healthyTint)
        #expect(payload.gauge?.detail?.contains("Codex 7d") == true)
    }

    @Test
    func `should use the lowest primary quota for the headline and automatic gauge`() {
        let payload = builder.payload(readings: [
            reading(3, quotaType: .weekly),
            reading(75),
            reading(40, provider: "codex", name: "Codex", resetsAt: Date().addingTimeInterval(2 * 3600)),
            reading(5, provider: "codex", name: "Codex", quotaType: .weekly),
        ])

        #expect(payload.tile?.body?.contains("Codex 5h, 40% left, resets in") == true)
        #expect(payload.tile?.tintHex == warningTint)
        #expect(payload.tile?.trailing != nil)
        #expect(payload.gauge?.value == "40")
        #expect(payload.gauge?.progress == 40)
        #expect(payload.gauge?.tintHex == warningTint)
        #expect(payload.gauge?.detail?.contains("Codex 5h, resets in") == true)
    }

    @Test
    func `should show the lowest primary quota on the widget gauge when the pinned window stops reporting`() {
        // A provider the user switched off, or a probe that stopped returning
        // that window, must not leave the widget blank.
        let payload = builder.payload(
            readings: [
                reading(3, quotaType: .weekly),
                reading(40),
                reading(70, provider: "codex", name: "Codex", quotaType: .weekly),
            ],
            gaugeSelection: NotifyGaugeSelection(providerId: "gemini", quotaKey: "session")
        )

        #expect(payload.gauge?.value == "40")
        #expect(payload.gauge?.detail?.contains("Claude 5h") == true)
    }

    // MARK: - Surfaces the user turned off

    @Test
    func `should send no Live Activity tile when the person turns it off`() {
        let payload = builder.payload(readings: [reading(42)], includesTile: false)

        #expect(payload.tile == nil)
        #expect(payload.gauge?.value == "42")
    }

    @Test
    func `should send no widget gauge when the person turns it off`() {
        let payload = builder.payload(readings: [reading(42)], includesGauge: false)

        #expect(payload.gauge == nil)
        #expect(payload.tile?.metrics.first?.value == "42")
    }

    @Test
    func `should send no Home Screen tile when the person turns it off`() {
        let payload = builder.payload(readings: [reading(42)], includesScreenTile: false)

        #expect(payload.screenTile == nil)
        #expect(payload.tile?.metrics.first?.value == "42")
    }

    @Test
    func `should still send the Home Screen tile when the Live Activity is turned off`() {
        // The two surfaces switch on and off separately, which is the whole
        // reason the payload carries them as two fields. A user who wants a tile
        // that stays and nothing on their Lock Screen must still get one.
        let payload = builder.payload(readings: [reading(42)], includesTile: false)

        #expect(payload.tile == nil)
        #expect(payload.screenTile?.metrics.first?.value == "42")
    }

    @Test
    func `should send the Home Screen the same tile as the Live Activity`() {
        // The gateway derives both routes' content contracts from one module and
        // takes the same body on either, so the client sends one body to both.
        // Building the two separately here could only produce two pictures of
        // one quota that were meant to be identical and one day were not.
        let payload = builder.payload(readings: [
            reading(8, provider: "claude", name: "Claude"),
            reading(70, provider: "codex", name: "Codex", quotaType: .weekly),
        ])

        #expect(payload.screenTile != nil)
        #expect(payload.screenTile == payload.tile)
    }

    // MARK: - The summary line

    @Test
    func `should summarise the provider, window, percentage left and time until reset`() {
        // Given a window that resets in a bit over two hours. The countdown
        // ticks while the test runs, so only its shape is asserted.
        let payload = builder.payload(readings: [
            reading(42, resetsAt: Date().addingTimeInterval(2 * 3600 + 30)),
        ])

        // Then
        #expect(payload.tile?.body?.contains("Claude 5h") == true)
        #expect(payload.tile?.body?.contains("42% left") == true)
        #expect(payload.tile?.body?.contains("resets in") == true)
        #expect(payload.tile?.trailing != nil)
    }

    @Test
    func `should order two accounts with the same name and window the same way every time`() {
        // An aggregating provider can report two accounts under one display
        // name, so the name is not a unique key and neither is the pair of name
        // and window. Swift's sort is not stable, so without a total comparator
        // these two could come back in either order, the payload would differ
        // between builds of identical state, and the driver would republish for
        // nothing on every refresh.
        let left = NotifyQuotaReading(
            providerId: "omp-work",
            providerName: "Oh My Pi",
            quota: UsageQuota(percentRemaining: 40, quotaType: .session, providerId: "omp-work")
        )
        let right = NotifyQuotaReading(
            providerId: "omp-home",
            providerName: "Oh My Pi",
            quota: UsageQuota(percentRemaining: 40, quotaType: .session, providerId: "omp-home")
        )

        let oneWay = NotifyPayloadBuilder.ordered([left, right]).map(\.providerId)
        let theOther = NotifyPayloadBuilder.ordered([right, left]).map(\.providerId)

        #expect(oneWay == theOther)
        #expect(oneWay == ["omp-home", "omp-work"])
    }

}

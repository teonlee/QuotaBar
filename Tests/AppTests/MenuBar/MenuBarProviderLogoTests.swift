import Testing
import AppKit
import Domain
@testable import AyBar

/// *Show Provider Logo*: a single readout can start with its provider's
/// logo too. Off by default — one readout has nothing to tell apart — and
/// several providers or accounts always show theirs.
@Suite @MainActor
struct MenuBarProviderLogoTests {
    @Test func `should show no logo beside a single readout unless the person asks for it`() {
        #expect(!StatusItemLabelDriver.showsPrimaryLogo(showsQuota: true, hasOtherReadouts: false, hasAccountName: false, logoAlways: false))
        #expect(StatusItemLabelDriver.showsPrimaryLogo(showsQuota: true, hasOtherReadouts: false, hasAccountName: false, logoAlways: true))
    }

    @Test func `should always show the logo when several readouts or an account name need telling apart`() {
        #expect(StatusItemLabelDriver.showsPrimaryLogo(showsQuota: true, hasOtherReadouts: true, hasAccountName: false, logoAlways: false))
        #expect(StatusItemLabelDriver.showsPrimaryLogo(showsQuota: true, hasOtherReadouts: false, hasAccountName: true, logoAlways: false))
    }

    @Test func `should show only the status icon, no logo, when the menu bar shows no quota`() {
        #expect(!StatusItemLabelDriver.showsPrimaryLogo(showsQuota: false, hasOtherReadouts: true, hasAccountName: true, logoAlways: true))
    }

    @Test func `should show the logo alone, without a chart icon, while waiting for the first reading`() {
        #expect(!StatusItemLabelDriver.showsStatusIcon(hasLabel: false, showsLogo: true))
        #expect(StatusItemLabelDriver.showsStatusIcon(hasLabel: false, showsLogo: false))
        #expect(!StatusItemLabelDriver.showsStatusIcon(hasLabel: true, showsLogo: false))
    }

    @Test func `should show the status icon at launch, since the fork draws no provider logo`() {
        var content = StatusItemLabelDriver.LabelContent(label: nil, fallbackStatus: .healthy, sessionPhase: nil, themeModeId: "dark")
        content.primaryProviderId = "claude"
        content.primaryProviderName = "Claude"
        let withProvider = StatusItemLabelDriver.compose(content, theme: DarkTheme())
        content.primaryProviderId = nil
        content.primaryProviderName = nil
        let chartOnly = StatusItemLabelDriver.compose(content, theme: DarkTheme())
        // an empty image would leave an invisible, unclickable status item
        #expect(withProvider.size.width > 0)
        #expect(withProvider.size.width == chartOnly.size.width)
    }

    @Test func `should keep the menu bar width when a provider is known, since the fork draws no logo`() {
        var content = StatusItemLabelDriver.LabelContent(
            label: MenuBarLabel(text: "5h 81%", status: .healthy, segments: [.init(text: "5h 81%", status: .healthy)]),
            fallbackStatus: .healthy, sessionPhase: nil, themeModeId: "dark"
        )
        let plain = StatusItemLabelDriver.compose(content, theme: DarkTheme())
        content.primaryProviderId = "claude"
        content.primaryProviderName = "Claude"
        let withProvider = StatusItemLabelDriver.compose(content, theme: DarkTheme())
        #expect(withProvider.size.width == plain.size.width)
    }
}

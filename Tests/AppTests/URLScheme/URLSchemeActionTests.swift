import Testing
import Foundation
@testable import AyBar

@Suite
struct URLSchemeActionTests {

    @Test(arguments: [
        ("aybar://open", URLSchemeAction.open),
        ("aybar://refresh", .refresh),
        ("aybar://settings", .settings),
    ])
    func `should open, refresh or show settings for each documented link`(string: String, expected: URLSchemeAction) {
        let url = URL(string: string)!
        #expect(URLSchemeAction(url: url) == expected)
    }

    @Test(arguments: [
        ("aybar:///open", URLSchemeAction.open),
        ("aybar:///refresh", .refresh),
        ("aybar:///settings", .settings),
    ])
    func `should treat the three-slash spelling of a link as the same action`(string: String, expected: URLSchemeAction) {
        let url = URL(string: string)!
        #expect(URLSchemeAction(url: url) == expected)
    }

    @Test
    func `should accept a link whatever its letter case`() {
        let url = URL(string: "AYBAR://Open")!
        #expect(URLSchemeAction(url: url) == .open)
    }

    // shim tests: remove with URLSchemeAction.legacyScheme
    @Test(arguments: [
        ("tosun-bar://open", URLSchemeAction.open),
        ("tosun-bar:///refresh", .refresh),
        ("TOSUN-BAR://Settings", .settings),
        ("tosun-bar://use?provider=claude&account=work", .use(provider: "claude", account: "work")),
        ("tosun-bar://show-anyway?provider=codex", .showAnyway(provider: "codex")),
    ])
    func `should still run a link sent under the old scheme`(string: String, expected: URLSchemeAction) {
        #expect(URLSchemeAction(url: URL(string: string)!) == expected)
    }

    @Test(arguments: ["tosun-bar://foo", "tosun-bar://open/extra", "tosun-barx://open", "tosun://open"])
    func `should ignore an old-scheme link that is not a documented one`(string: String) {
        #expect(URLSchemeAction(url: URL(string: string)!) == nil)
    }

    @Test(arguments: [
        "aybar://foo",
        "aybar://",
        "aybar:///",
        "aybar://refresh/other?unexpected=1",
        "aybar://open?x=1",
        "aybar://open#top",
        "aybar://open/",
        "aybar://open/extra",
        "aybar:///open/extra",
        "aybar:///settings/",
        "aybar:///settings?x=1",
        "aybar://guest@refresh",
        "aybar://refresh:443",
        "aybar://user:pass@settings",
        "https://open",
    ])
    func `should ignore any link that is not exactly a documented one`(string: String) {
        let url = URL(string: string)!
        #expect(URLSchemeAction(url: url) == nil)
    }

    // MARK: - show-anyway: one click on a resting product

    @Test(arguments: [
        ("aybar://show-anyway?provider=claude", "claude"),
        ("aybar:///show-anyway?provider=codex", "codex"),
        // Real ids aren't all builtin-shaped: extensions are `ext-<manifest id>`,
        // custom ones come from an imported definition. The parser refuses only
        // the unsafe; the handler resolves the name against the products.
        ("aybar://show-anyway?provider=ext-my-tool.v2", "ext-my-tool.v2"),
        ("aybar://show-anyway?provider=ext-a-very-long-extension-identifier-1234567890",
         "ext-a-very-long-extension-identifier-1234567890"),
    ])
    func `should show the named resting provider anyway from its link`(string: String, provider: String) {
        #expect(URLSchemeAction(url: URL(string: string)!) == .showAnyway(provider: provider))
    }

    @Test(arguments: [
        "aybar://show-anyway",
        "aybar://show-anyway?provider=",
        "aybar://show-anyway?provider=claude&x=1",
        "aybar://show-anyway?provider=claude&provider=codex",
        "aybar://show-anyway?provider=claude%0A",
        "aybar://show-anyway?provider=claude&account=work",
        "aybar://show-anyway/extra?provider=claude",
        "aybar://show-anyway?provider=claude#top",
    ])
    func `should ignore a show-anyway link that isn't exactly one provider`(string: String) {
        #expect(URLSchemeAction(url: URL(string: string)!) == nil)
    }

    @Test
    func `should read back the link a resting product's notice opens`() {
        let link = URLSchemeAction.showAnywayLink(provider: "claude")

        #expect(link.absoluteString == "aybar://show-anyway?provider=claude")
        #expect(URLSchemeAction(url: link) == .showAnyway(provider: "claude"))
    }

    // MARK: - use: which login new terminal sessions start with

    @Test(arguments: [
        ("aybar://use?provider=claude&account=work", "claude", "work"),
        ("aybar:///use?provider=codex&account=default", "codex", "default"),
        ("aybar://use?account=Work%20%E2%80%94%20Acme&provider=claude", "claude", "Work — Acme"),
    ])
    func `should pick the named provider's login for new terminal sessions from a use link`(string: String, provider: String, account: String) {
        #expect(URLSchemeAction(url: URL(string: string)!) == .use(provider: provider, account: account))
    }

    @Test(arguments: [
        "aybar://use",
        "aybar://use?provider=claude",
        "aybar://use?account=work",
        "aybar://use?provider=claude&account=",
        "aybar://use?provider=claude&account=work&x=1",
        "aybar://use?provider=claude&provider=codex&account=work",
        "aybar://use?provider=../claude&account=work",
        "aybar://use/extra?provider=claude&account=work",
        "aybar://use?provider=claude&account=work#top",
        "aybar://guest@use?provider=claude&account=work",
    ])
    func `should ignore a use link that isn't exactly one provider and one login`(string: String) {
        #expect(URLSchemeAction(url: URL(string: string)!) == nil)
    }
}

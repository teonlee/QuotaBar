import Testing
import AppKit
import Foundation
import Domain
@testable import AyBar

/// *Gateway logins*: the login watcher's file, read for broken logins. No
/// file says nothing, an old file says the watcher stopped, and only a
/// current one can mark a login broken.
@Suite @MainActor
struct GatewayLoginsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func file(updated: Date, items: String) -> Data {
        Data("""
        {"updated": \(updated.timeIntervalSince1970), "ok": false, "items": [\(items)]}
        """.utf8)
    }

    private let okProbe = """
    {"id": "probe:work", "kind": "probe", "label": "work sessions", "state": "ok", "reason": "", "hint": "login-work", "since": 1799990000.5}
    """
    private let failingProbe = """
    {"id": "probe:home", "kind": "probe", "label": "home sessions", "state": "failing", "reason": "HTTP 503 auth_unavailable", "hint": "login-home", "since": 1799999000.0}
    """
    private let deadCredential = """
    {"id": "credential:a", "kind": "credential", "label": "claude person@example.com", "state": "dead", "reason": "refresh token revoked", "since": 1799998000, "expires": 1800100000}
    """
    private let erroredGateway = """
    {"id": "gateway", "kind": "gateway", "label": "gateway", "state": "error", "reason": "connection refused"}
    """

    @Test func `should say nothing when there is no watcher file`() {
        #expect(GatewayLoginsState.reading(nil, now: now) == .silent)
    }

    @Test func `should say nothing when the file cannot be read as a report`() {
        #expect(GatewayLoginsState.reading(Data("not json".utf8), now: now) == .silent)
        #expect(GatewayLoginsState.reading(Data(#"{"items": []}"#.utf8), now: now) == .silent)
    }

    @Test func `should show no broken login when every login is ok`() {
        let state = GatewayLoginsState.reading(file(updated: now, items: okProbe), now: now)
        #expect(state == .current(broken: []))
        #expect(state.broken.isEmpty)
    }

    @Test func `should mark failing, dead and errored logins broken`() {
        let data = file(updated: now.addingTimeInterval(-60), items: [okProbe, failingProbe, deadCredential, erroredGateway].joined(separator: ","))
        let broken = GatewayLoginsState.reading(data, now: now).broken
        #expect(broken.map(\.id) == ["probe:home", "credential:a", "gateway"])
        #expect(broken[0].reason == "HTTP 503 auth_unavailable")
        #expect(broken[0].hint == "login-home")
        #expect(broken[0].since == Date(timeIntervalSince1970: 1_799_999_000))
        #expect(broken[1].hint == nil)
        #expect(broken[1].expires == Date(timeIntervalSince1970: 1_800_100_000))
        #expect(broken[2].since == nil)
    }

    @Test func `should not call a login broken for a state it does not know`() {
        let unknown = #"{"id": "probe:x", "label": "x", "state": "checking"}"#
        #expect(GatewayLoginsState.reading(file(updated: now, items: unknown), now: now).broken.isEmpty)
    }

    @Test func `should report a stopped watcher, not a broken login, when the file is over twenty minutes old`() {
        let updated = now.addingTimeInterval(-21 * 60)
        let state = GatewayLoginsState.reading(file(updated: updated, items: failingProbe), now: now)
        #expect(state == .stale(lastUpdate: updated))
        #expect(state.broken.isEmpty)
    }

    @Test func `should still trust a file written just under twenty minutes ago`() {
        let state = GatewayLoginsState.reading(file(updated: now.addingTimeInterval(-19 * 60), items: failingProbe), now: now)
        #expect(state.broken.count == 1)
    }

    @Test func `should pick up a login that breaks and one that recovers on the next read`() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "gateway-logins-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "status.json")
        let logins = GatewayLogins(file: url, legacyFile: nil)

        logins.refresh(now: now)
        #expect(logins.state == .silent)

        try file(updated: now, items: failingProbe).write(to: url)
        logins.refresh(now: now)
        #expect(logins.broken.map(\.label) == ["home sessions"])

        try file(updated: now, items: okProbe).write(to: url)
        logins.refresh(now: now)
        #expect(logins.state == .current(broken: []))

        try FileManager.default.removeItem(at: url)
        logins.refresh(now: now)
        #expect(logins.state == .silent)
    }

    // shim test: remove with GatewayLogins.legacyFile
    @Test func `should read the watcher's file from before the rename only while the new one is missing`() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "gateway-logins-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "status.json")
        let legacy = folder.appending(path: "legacy-status.json")
        let logins = GatewayLogins(file: url, legacyFile: legacy)

        try file(updated: now, items: failingProbe).write(to: legacy)
        logins.refresh(now: now)
        #expect(logins.broken.map(\.label) == ["home sessions"])

        try file(updated: now, items: okProbe).write(to: url)
        logins.refresh(now: now)
        #expect(logins.state == .current(broken: []))
    }

    @Test func `should name each broken login in the tooltip and nothing when all are fine`() {
        #expect(GatewayLoginWords.tooltip([]) == nil)
        #expect(GatewayLoginWords.tooltip(["home sessions"]) == "Login broken: home sessions")
        #expect(GatewayLoginWords.tooltip(["a", "b"]) == "Logins broken: a, b")
    }

    @Test func `should say since what time a login broke, with the day when not today`() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let today = Date(timeIntervalSince1970: 1_800_000_000) // 2027-01-15 08:00 UTC
        #expect(GatewayLoginWords.since(today.addingTimeInterval(-25 * 60), now: today, calendar: calendar) == "since 07:35")
        #expect(GatewayLoginWords.since(today.addingTimeInterval(-26 * 3600), now: today, calendar: calendar) == "since Jan 14, 06:00")
    }

    @Test func `should add a red dot to the menu bar only while a login is broken`() {
        var content = StatusItemLabelDriver.LabelContent(label: nil, fallbackStatus: .healthy, sessionPhase: nil, themeModeId: "dark")
        let fine = StatusItemLabelDriver.compose(content, theme: DarkTheme())
        content.brokenLogins = ["home sessions"]
        let broken = StatusItemLabelDriver.compose(content, theme: DarkTheme())
        #expect(broken.size.width == fine.size.width + StatusItemLabelDriver.brokenLoginDot.size.width + 3)
        #expect(content != StatusItemLabelDriver.LabelContent(label: nil, fallbackStatus: .healthy, sessionPhase: nil, themeModeId: "dark"))
    }
}

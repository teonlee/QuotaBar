import Foundation
import Testing
@testable import Infrastructure

/// The one-time move of `~/.tosun-bar` and `~/.config/tosun-bar` at launch,
/// against a home folder of its own.
@Suite
struct RenameMigrationTests {
    private let home: URL
    private let migration: RenameMigration
    private let files = FileManager.default

    init() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("rename-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        migration = RenameMigration(home: home)
    }

    @Test
    func `should do nothing on a fresh install`() throws {
        defer { cleanUp() }

        #expect(migration.run() == [.nothingToMove, .nothingToMove])
        #expect(try files.contentsOfDirectory(atPath: home.path).isEmpty)
    }

    @Test
    func `should move the old folders and leave a link at each old path`() throws {
        defer { cleanUp() }
        try write(".tosun-bar/usage-history/claude.json", "{}")
        try write(".config/tosun-bar/gateway.json", #"{"api_key":"k"}"#)
        try write(".tosun-bar/credentials.json", "{}")
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path(".tosun-bar/credentials.json"))

        #expect(migration.run() == [.moved, .moved])

        #expect(!isLink(".aybar") && !isLink(".config/aybar"))
        #expect(try read(".aybar/usage-history/claude.json") == "{}")
        #expect(try read(".config/aybar/gateway.json") == #"{"api_key":"k"}"#)
        #expect(try files.attributesOfItem(atPath: path(".aybar/credentials.json"))[.posixPermissions] as? Int == 0o600)
        #expect(isLink(".tosun-bar") && isLink(".config/tosun-bar"))
        #expect(try read(".config/tosun-bar/gateway.json") == #"{"api_key":"k"}"#)
    }

    @Test
    func `should point account folders in settings at the new folder`() throws {
        defer { cleanUp() }
        let folder = "\(home.path)/.tosun-bar/accounts/claude/9f1c"
        try write(".tosun-bar/settings.json", String(decoding: try JSONSerialization.data(withJSONObject: [
            "accounts": ["claude": [["folder": folder]]],
            "claude": ["keyFile": "~/.config/tosun-bar/gateway.json"],
            "other": "/elsewhere/.tosun-bar/x",
        ]), as: UTF8.self))

        migration.run()

        let settings = try JSONSerialization.jsonObject(with: Data(read(".aybar/settings.json").utf8)) as? [String: Any]
        let accounts = (settings?["accounts"] as? [String: Any])?["claude"] as? [[String: String]]
        #expect(accounts?.first?["folder"] == "\(home.path)/.aybar/accounts/claude/9f1c")
        #expect((settings?["claude"] as? [String: String])?["keyFile"] == "~/.config/aybar/gateway.json")
        #expect(settings?["other"] as? String == "/elsewhere/.tosun-bar/x")
    }

    @Test
    func `should change nothing when run again`() throws {
        defer { cleanUp() }
        try write(".tosun-bar/settings.json", #"{"a":1}"#)
        migration.run()
        let before = try read(".aybar/settings.json")

        #expect(migration.run() == [.alreadyMoved, .nothingToMove])
        #expect(try read(".aybar/settings.json") == before)
        #expect(isLink(".tosun-bar"))
    }

    @Test
    func `should keep both folders as they are when the new one already exists`() throws {
        defer { cleanUp() }
        try write(".tosun-bar/settings.json", "old")
        try write(".aybar/settings.json", "new")
        try write(".config/tosun-bar/gateway.json", "old")
        try write(".config/aybar/gateway.json", "new")

        #expect(migration.run() == [.bothPresent, .bothPresent])

        #expect(try read(".aybar/settings.json") == "new")
        #expect(try read(".tosun-bar/settings.json") == "old")
        #expect(try read(".config/aybar/gateway.json") == "new")
        #expect(!isLink(".tosun-bar") && !isLink(".config/tosun-bar"))
    }

    @Test
    func `should not write over a new path that is only a dangling link`() throws {
        defer { cleanUp() }
        try write(".tosun-bar/settings.json", "old")
        try files.createSymbolicLink(atPath: path(".aybar"), withDestinationPath: "nowhere")

        #expect(migration.run().first == .bothPresent)
        #expect(try read(".tosun-bar/settings.json") == "old")
    }

    @Test
    func `should count an old path already linked to the new folder as moved`() throws {
        defer { cleanUp() }
        try write(".aybar/settings.json", "new")
        try files.createSymbolicLink(atPath: path(".tosun-bar"), withDestinationPath: ".aybar")

        #expect(migration.run().first == .alreadyMoved)
        #expect(try read(".aybar/settings.json") == "new")
    }

    @Test
    func `should move an old path that is a link to somewhere else as a link`() throws {
        defer { cleanUp() }
        try write("dotfiles/bar/gateway.json", "key")
        try files.createDirectory(at: home.appendingPathComponent(".config"), withIntermediateDirectories: true)
        try files.createSymbolicLink(atPath: path(".config/tosun-bar"), withDestinationPath: path("dotfiles/bar"))

        #expect(migration.run() == [.nothingToMove, .moved])

        #expect(isLink(".config/aybar"))
        #expect(try files.destinationOfSymbolicLink(atPath: path(".config/aybar")) == path("dotfiles/bar"))
        #expect(try read(".config/aybar/gateway.json") == "key")
        #expect(try read(".config/tosun-bar/gateway.json") == "key")
        #expect(!isLink("dotfiles/bar"))
    }

    @Test
    func `should leave a dangling old link alone`() throws {
        defer { cleanUp() }
        try files.createSymbolicLink(atPath: path(".tosun-bar"), withDestinationPath: "gone")

        #expect(migration.run().first == .nothingToMove)
        #expect(!files.fileExists(atPath: path(".aybar")))
    }

    @Test
    func `should rename only paths under the old folders`() {
        #expect(migration.renamedPath("~/.tosun-bar") == "~/.aybar")
        #expect(migration.renamedPath("\(home.path)/.config/tosun-bar/nanogpt.json") == "\(home.path)/.config/aybar/nanogpt.json")
        #expect(migration.renamedPath("~/.tosun-barn/x") == "~/.tosun-barn/x")
        #expect(migration.renamedPath("tosun-bar") == "tosun-bar")
    }

    // MARK: - Helpers

    private func path(_ name: String) -> String {
        home.appendingPathComponent(name).path
    }

    private func write(_ name: String, _ text: String) throws {
        let url = home.appendingPathComponent(name)
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func read(_ name: String) throws -> String {
        try String(contentsOf: home.appendingPathComponent(name), encoding: .utf8)
    }

    private func isLink(_ name: String) -> Bool {
        (try? files.destinationOfSymbolicLink(atPath: path(name))) != nil
    }

    private func cleanUp() {
        try? files.removeItem(at: home)
    }
}

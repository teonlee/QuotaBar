import Foundation
import Mockable
import Providers
@testable import DataSources
import Quotas
import Testing

/// Every subscription provider signs in inside QuotaBar (no API key): its
/// definition says how — the vendor's browser login, its CLI's login in a
/// folder of its own, this Mac's app login, or a signed-in folder / session.
@MainActor @Suite
struct SubscriptionSignInTests {
    typealias Subscription = ProviderDefinition.Accounts.Subscription

    /// The twenty subscription providers, how each signs in, and the ways
    /// *Add Account* offers, easiest first.
    static let expected: [(id: String, group: Subscription, ways: [AddAccountWay])] = [
        ("claude", .browser, [.signIn, .folder]),
        ("codex", .browser, [.signIn, .folder]),
        ("antigravity", .browser, [.signIn, .folder]),
        ("gemini", .browser, [.signIn, .folder, .form]),
        ("grok", .cli, [.signIn, .folder, .form]),
        ("kiro", .cli, [.signIn, .folder, .form]),
        ("kimi", .cli, [.signIn, .folder, .form]),
        ("cline", .cli, [.signIn, .folder, .form]),
        ("ampcode", .cli, [.signIn, .folder, .form]),
        ("commandcode", .cli, [.signIn, .folder, .form]),
        ("meta-muse", .cli, [.signIn, .folder]),
        ("omp", .cli, [.signIn, .folder]),
        ("cursor", .app, [.thisMac, .form]),
        ("copilot", .app, [.thisMac, .form]),
        ("windsurf", .app, [.thisMac]),
        ("jetbrains", .app, [.thisMac]),
        ("devin", .session, [.thisMac, .form]),
        ("mistral", .session, [.thisMac, .form]),
        ("opencode-go", .session, [.folder, .thisMac, .form]),
        ("alibaba", .session, [.thisMac, .form]),
    ]

    @Test func `should offer every subscription provider a way to sign in that needs no API key`() throws {
        for (id, group, ways) in Self.expected {
            let accounts = try #require(try ProviderFactory.builtIn(id).accounts, "\(id) has no accounts")
            #expect(accounts.subscription == group, "\(id)")
            #expect(accounts.ways == ways, "\(id)")
            #expect(accounts.ways.first != .form, "\(id) leads with a key")
        }
    }

    @Test func `should list exactly the twenty subscription providers in the overview's groups`() throws {
        let grouped = ProviderFactory.builtInDefinitions.values.filter { $0.accounts?.subscription != nil }.map(\.id).sorted()
        #expect(grouped == Self.expected.map(\.id).sorted())
    }

    @Test func `should keep each sign-in's definition the same when written back`() throws {
        for (id, _, _) in Self.expected {
            let definition = try ProviderFactory.builtIn(id)
            let again = try ProviderDefinition.parse(JSONEncoder().encode(definition))
            #expect(again.accounts == definition.accounts, "\(id)")
        }
    }

    @Test func `should reach a quota reader for every subscription folder without entering a key`() throws {
        for (id, _, ways) in Self.expected where ways.contains(.folder) {
            let definition = try ProviderFactory.builtIn(id)
            let sources = try definition.dataSources(findingWhoIsSignedInTo: "/Users/example/isolated")
            #expect(!sources.isEmpty, "No subscription reader for \(id)")
        }
    }

    // MARK: - Antigravity

    @Test func `should sign in to Antigravity with agy login in a new home, never the Keychain`() throws {
        let call = try #require(try ProviderFactory.builtIn("antigravity").signInCall(into: "/Users/me/.aybar/accounts/antigravity/1"))
        #expect(call.statusArgs == ["login", "--status"])
        #expect(call.cli == "agy")
        #expect(call.args == ["login"])
        #expect(call.environment.set["HOME"] == "/Users/me/.aybar/accounts/antigravity/1")
        #expect(call.environment.set["AGY_CLI_FORCE_FILE_TOKEN_STORAGE"] == "true")
    }

    /// After Google's page says "Sign-in complete", agy 1.6.1 asks which plan
    /// to use ("Select a plan for …"); with no terminal to answer it, it
    /// prints "login cancelled" and exits 1. So it signs in in Terminal.
    @Test func `should sign in to Antigravity in Terminal, where agy can ask which plan to use`() throws {
        let definition = try ProviderFactory.builtIn("antigravity")
        #expect(definition.accounts?.signIn?.terminal == true)
    }

    @Test func `should not add an Antigravity Terminal sign-in until agy says it is signed in`() async throws {
        let (provider, folder, root) = try antigravitySignIn()
        defer { try? FileManager.default.removeItem(at: root) }

        await #expect(throws: (any Error).self) { try await provider.accounts.finishSignIn(in: folder, with: statusRunner(false)) }

        #expect(provider.accounts.count == 1)
        #expect(FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func `should add an Antigravity Terminal sign-in once agy says it is signed in`() async throws {
        let (provider, folder, root) = try antigravitySignIn()
        defer { try? FileManager.default.removeItem(at: root) }

        let account = try await provider.accounts.finishSignIn(in: folder, with: statusRunner(true))

        #expect(account.madeBy == .signIn)
        #expect(provider.accounts.count == 2)
    }

    @Test func `should say what agy printed in Terminal, with its verification link, when it isn't signed in`() async throws {
        let (provider, folder, root) = try antigravitySignIn()
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(("\u{1B}[31m✗ Error: Account verification is required for your personal Antigravity plan.\r\n"
            + "Verify your account to continue. (https://accounts.google.com/signin/continue?plt=AKgnsbtXyz0123456789abcdefABCDEF0123456789)\u{1B}[0m\r\n")
            .utf8).write(to: folder.appendingPathComponent("sign-in.log"))

        let error = await #expect(throws: TerminalSignInNotFinished.self) {
            try await provider.accounts.finishSignIn(in: folder, with: statusRunner(false))
        }

        #expect(error?.localizedDescription == "Antigravity reported: Error: Account verification is required for your personal Antigravity plan. "
            + "Verify your account to continue. (https://accounts.google.com/signin/continue?plt=AKgnsbtXyz0123456789abcdefABCDEF0123456789)")
        #expect(error?.link?.host == "accounts.google.com")
        #expect(error?.link?.path == "/signin/continue")
    }

    @Test func `should keep saying agy hasn't signed in when Terminal printed no error`() async throws {
        let (provider, folder, root) = try antigravitySignIn()
        defer { try? FileManager.default.removeItem(at: root) }

        let error = await #expect(throws: TerminalSignInNotFinished.self) {
            try await provider.accounts.finishSignIn(in: folder, with: statusRunner(false))
        }

        #expect(error?.localizedDescription == "Antigravity doesn't say you're signed in yet.")
        #expect(error?.link == nil)
    }

    @Test func `should leave no Terminal record in the folder of an added login`() async throws {
        let (provider, folder, root) = try antigravitySignIn()
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["sign-in.log", "sign-in.typescript"] {
            try Data("access_token=secret".utf8).write(to: folder.appendingPathComponent(name))
        }

        try await provider.accounts.finishSignIn(in: folder, with: statusRunner(true))

        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    private func antigravitySignIn() throws -> (Provider, URL, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("agy-signin-\(UUID().uuidString)")
        let folder = root.appendingPathComponent("antigravity/new")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let definition = try ProviderFactory.builtIn("antigravity")
        let provider = Provider(definition: definition, settings: InMemoryProviderSettings(),
                                makeDataSource: { source, _ in DataSources.make(source, providerId: definition.id) })
        return (provider, folder, root)
    }

    private func statusRunner(_ signedIn: Bool) -> AccountSignIn {
        let process = MockSignInProcess()
        given(process).run(executable: .any, arguments: .any, environment: .any, directory: .any, timeout: .any)
            .willReturn(signedIn ? 0 : 1)
        return AccountSignIn(process: process, locate: { $0 == "agy" ? "/opt/homebrew/bin/agy" : nil }, environment: { [:] })
    }

    @Test func `should read an added Antigravity account only with agy usage in its own home`() throws {
        let definition = try ProviderFactory.builtIn("antigravity")
        let sources = try definition.dataSources(forAccount: ["folder": "/Users/me/agy-work", "accountId": "/Users/me/agy-work"])
        #expect(sources.map(\.kind) == ["cli"])
        guard case .command(let call) = try #require(sources.first).fetch else { Issue.record("not a command"); return }
        #expect(call.args == ["usage", "--json"])
        #expect(call.environment.set["HOME"] == "/Users/me/agy-work")
        #expect(call.environment.set["AGY_CLI_FORCE_FILE_TOKEN_STORAGE"] == "true")
    }

    @Test func `should find agy where Homebrew and the installer put it`() throws {
        let definition = try ProviderFactory.builtIn("antigravity")
        #expect(definition.cli == "agy")
        #expect(definition.cliPlaces.contains("/opt/homebrew/bin/agy"))
        #expect(definition.cliPlaces.contains("/usr/local/bin/agy"))
    }

    @Test func `should keep the default Antigravity login on the app, then Google, then agy`() throws {
        let definition = try ProviderFactory.builtIn("antigravity")
        #expect(definition.defaultDataSource == "local")
        #expect(definition.dataSource("local")?.fallback?.to == "cloud")
        #expect(definition.dataSource("cloud")?.fallback?.to == "cli")
    }

    @Test func `should show Google AI Pro quota, plan and email from agy usage`() async throws {
        let usage = #"{"quotaSummary":{"groups":[{"buckets":[{"bucketId":"gemini-5h","remainingFraction":0.75,"resetTime":"2026-12-21T20:00:00Z"},{"bucketId":"gemini-weekly","remainingFraction":0.5}]}]},"email":"user@example.com","tier":"Google AI Pro"}"#
        let home = FileManager.default.temporaryDirectory.path
        let provider = antigravity(answering: usage, accounts: [
            ProviderAccountConfig(accountId: "work", label: "", probeConfig: ["folder": home, "accountId": home], madeBy: .signIn),
        ])
        let account = try #require(provider.accounts.first { !$0.isDefault })
        let snapshot = try await provider.refresh(account)
        #expect(snapshot.quotas.map(\.percentRemaining) == [75, 50])
        #expect(snapshot.quotas.map(\.quotaType) == [.session, .weekly])
        #expect(account.accountEmail == "user@example.com")
        #expect(snapshot.accountTier?.badgeText.uppercased() == "GOOGLE AI PRO")
    }

    /// `agy usage --json` as agy 1.6.1 prints it: `response` is a text table,
    /// and the groups are two levels down, under `command.data`.
    static let agy161Usage = #"{"conversation_id":"","status":"SUCCESS","response":"Gemini Models\tWeekly Limit Remaining\t100%\t2026-12-29T01:58:50Z\nGemini Models\tFive Hour Limit Remaining\t100%\t2026-12-22T06:58:50Z\nClaude and GPT models\tWeekly Limit Remaining\t100%\t\nClaude and GPT models\tFive Hour Limit Remaining\t100%\t\n","duration_seconds":0,"num_turns":0,"usage":{"input_tokens":0,"output_tokens":0,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":0},"command":{"name":"usage","data":{"description":"...","groups":[{"name":"Gemini Models","description":"...","buckets":[{"id":"gemini-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":1,"reset_time":"2026-12-29T01:58:50Z"},{"id":"gemini-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1,"reset_time":"2026-12-22T06:58:50Z"}]},{"name":"Claude and GPT models","description":"...","buckets":[{"id":"3p-weekly","name":"Weekly Limit Remaining","window":"weekly","remaining_fraction":1},{"id":"3p-5h","name":"Five Hour Limit Remaining","window":"5h","remaining_fraction":1}]}]}}}"#

    @Test func `should show Google AI Pro quota from agy 1.6.1's usage, whose groups sit under its command's data`() async throws {
        let home = try agyHome(login: nil)
        defer { try? FileManager.default.removeItem(at: home) }
        let provider = antigravity(answering: Self.agy161Usage, accounts: [
            ProviderAccountConfig(accountId: "work", label: "", probeConfig: ["folder": home.path, "accountId": home.path], madeBy: .signIn),
        ])
        let account = try #require(provider.accounts.first { !$0.isDefault })

        let snapshot = try await provider.refresh(account)

        #expect(snapshot.quotas.map(\.percentRemaining) == [100, 100, 100, 100])
        #expect(snapshot.quotas.map(\.quotaType) == [.session, .weekly, .modelSpecific("Claude 5h"), .modelSpecific("Claude 7d")])
        #expect(snapshot.quotas.first?.resetsAt == ISO8601DateFormatter().date(from: "2026-12-22T06:58:50Z"))
    }

    @Test func `should name an added Antigravity account by the email and plan its agy login holds when usage names none`() async throws {
        let home = try agyHome(login: #"{"token":{"access_token":"secret"},"auth_method":"consumer","unified":true,"id_token_email":"user@example.com","tier_display_name":"Google AI Pro"}"#)
        defer { try? FileManager.default.removeItem(at: home) }
        let provider = antigravity(answering: Self.agy161Usage, accounts: [
            ProviderAccountConfig(accountId: "work", label: "", probeConfig: ["folder": home.path, "accountId": home.path], madeBy: .signIn),
        ])
        let account = try #require(provider.accounts.first { !$0.isDefault })

        let snapshot = try await provider.refresh(account)

        #expect(snapshot.quotas.count == 4)
        #expect(account.accountEmail == "user@example.com")
        #expect(snapshot.accountTier?.badgeText.uppercased() == "GOOGLE AI PRO")
    }

    @Test func `should hand agy's login file to the usage reader for its email and plan, never its token`() throws {
        let sources = try ProviderFactory.builtIn("antigravity").dataSources(forAccount: ["folder": "/Users/me/agy-work", "accountId": "/Users/me/agy-work"])
        let login = try #require(sources.first?.context["agyLogin"])
        #expect(login.path == "/Users/me/agy-work/.gemini/antigravity-cli/antigravity-oauth-token-unified")
        #expect(Set(login.fields.keys) == ["email", "plan"])
    }

    /// A home folder for an added login; `login` is agy's login file in it.
    private func agyHome(login: String?) throws -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("agy-home-\(UUID().uuidString)")
        let folder = home.appendingPathComponent(".gemini/antigravity-cli")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let login { try Data(login.utf8).write(to: folder.appendingPathComponent("antigravity-oauth-token-unified")) }
        return home
    }

    private func antigravity(answering usage: String, accounts: [ProviderAccountConfig]) -> Provider {
        let commands = MockCLIExecutor()
        given(commands).locate(.any).willProduce { @Sendable binary in binary == "agy" ? "/opt/homebrew/bin/agy" : nil }
        given(commands).execute(binary: .any, args: .any, input: .any, timeout: .any, workingDirectory: .any, autoResponses: .any)
            .willProduce { @Sendable _, args, _, _, _, _ in CLIResult(output: args.contains("usage") ? usage : "") }
        let definition = try! ProviderFactory.builtIn("antigravity")
        let folders = MockLoginFolders()
        given(folders).exists(.any).willReturn(true)
        return Provider(definition: definition, settings: InMemoryProviderSettings(), accounts: accounts, makeDataSource: { source, _ in
            DataSources.make(source, providerId: definition.id, cliExecutor: commands, network: MockNetworkClient(),
                             makeTransport: { _, _, _, _ in MockRPCTransport() },
                             keychain: StubKeychain { _, _ in nil },
                             scripts: ProviderFactory.builtInScripts, environment: { _ in nil },
                             homeDirectory: FileManager.default.temporaryDirectory, running: [], now: { Date() })
        }, folders: folders)
    }

    // MARK: - Gemini

    @Test func `should sign Gemini in with its CLI in a new home and read the login from its folder`() throws {
        let definition = try ProviderFactory.builtIn("gemini")
        let call = try #require(try definition.signInCall(into: "/Users/me/gemini-work"))
        #expect(definition.accounts?.signIn?.terminal == true)
        #expect(call.args.isEmpty)
        #expect(call.cli == "gemini")
        #expect(call.environment.set["GEMINI_CLI_HOME"] == "/Users/me/gemini-work")
        #expect(call.environment.set["GOOGLE_GENAI_USE_GCA"] == "true")
        let folder = try #require(definition.accounts?.folder)
        #expect(folder.values(at: "/Users/me/gemini-work") == ["folder": "/Users/me/gemini-work", "home": "/Users/me/gemini-work"])
        #expect(folder.signedInFiles(at: "/Users/me/gemini-work") == ["/Users/me/gemini-work/.gemini/oauth_creds.json"])
    }

    @Test func `should send Google AI Pro to Antigravity and keep the license folder as the advanced way`() throws {
        let accounts = try #require(try ProviderFactory.builtIn("gemini").accounts)
        #expect(accounts.handOff?.provider == "antigravity")
        #expect(accounts.handOff?.button == "Switch to Antigravity")
        #expect(accounts.advanced?.title == "Code Assist License Folder")
        #expect(accounts.form.map(\.id) == ["home"])
    }

    @Test func `should name Gemini's data source for the CLI login it reads, not an API`() throws {
        #expect(try ProviderFactory.builtIn("gemini").dataSource("api")?.label == "Gemini CLI login")
    }

    @Test func `should keep a Gemini account added by its home folder running`() throws {
        let sources = try ProviderFactory.builtIn("gemini").dataSources(forAccount: ["home": "/Users/me/old-gemini"])
        #expect(sources.map(\.kind) == ["api"])
    }

    // MARK: - CLI sign-in in a home of its own

    @Test func `should sign a CLI in through Terminal in a new home when its login asks questions`() throws {
        for id in ["grok", "kiro", "kimi", "cline", "ampcode", "commandcode", "meta-muse", "omp"] {
            let definition = try ProviderFactory.builtIn(id)
            #expect(definition.accounts?.signIn?.terminal == true, "\(id)")
            let call = try #require(try definition.signInCall(into: "/Users/me/x"), "\(id)")
            let home = call.environment.set["HOME"] ?? call.environment.set["KIMI_SHARE_DIR"]
            #expect(home == "/Users/me/x", "\(id)")
        }
    }

    @Test func `should never put a home-folder login in the person's terminal`() throws {
        for id in ["antigravity", "grok", "kiro", "cline", "ampcode", "commandcode", "meta-muse", "omp"] {
            let provider = try ProviderFactory.make(id, settings: InMemoryProviderSettings(), loginsInUse: MockLoginsInUse())
            #expect(provider.inUse == nil, "\(id)")
        }
    }

    @Test func `should keep an Amp account added by its access token running without a home folder`() throws {
        let sources = try ProviderFactory.builtIn("ampcode").dataSources(forAccount: [:])
        guard case .command(let call) = try #require(sources.first { $0.kind == "cli" }).fetch else { Issue.record("not a command"); return }
        #expect(call.environment.set["HOME"] == nil)
        #expect(call.environment.set["AMP_API_KEY"] == "{{token}}")
    }

    @Test func `should keep a Cline account added by its key running without its login file`() throws {
        let sources = try ProviderFactory.builtIn("cline").dataSources(forAccount: [:])
        #expect(sources.map(\.kind) == ["api"])
    }

    @Test func `should read Cline's login from a signed-in home's own folder`() throws {
        let definition = try ProviderFactory.builtIn("cline")
        let sources = try definition.dataSources(forAccount: ["folder": "/Users/me/cline-work", "accountId": "/Users/me/cline-work"])
        let encoded = String(decoding: try JSONEncoder().encode(sources), as: UTF8.self)
        #expect(encoded.contains(#"\/Users\/me\/cline-work\/.cline\/data\/settings\/providers.json"#))
        #expect(!encoded.contains("~/.cline"))
    }

    @Test func `should read the default Cline login where it always was`() throws {
        let definition = try ProviderFactory.builtIn("cline")
        let encoded = String(decoding: try JSONEncoder().encode(definition.dataSources(forDefaultAccount: definition.defaultAccountValues)), as: UTF8.self)
        #expect(encoded.contains(#"~\/.cline\/data\/settings\/providers.json"#))
    }

    // MARK: - This Mac's app login

    @Test func `should switch Copilot to the GitHub CLI login when this Mac's login is chosen`() throws {
        let provider = try ProviderFactory.make("copilot", settings: InMemoryProviderSettings())
        #expect(provider.configuration.activeKind == "billing")
        let account = try provider.accounts.useThisMac()
        #expect(account.isDefault)
        #expect(provider.configuration.activeKind == "copilotAPI")
    }

    @Test func `should resume the default login when this Mac's app login is chosen`() throws {
        let provider = try ProviderFactory.make("windsurf", settings: InMemoryProviderSettings())
        provider.defaultAccount.isPaused = true
        let account = try provider.accounts.useThisMac()
        #expect(account === provider.defaultAccount)
        #expect(!account.isPaused)
    }

    @Test func `should refuse this Mac's login for a provider that reads none`() throws {
        let provider = try ProviderFactory.make("deepseek", settings: InMemoryProviderSettings())
        #expect(throws: (any Error).self) { try provider.accounts.useThisMac() }
    }

    // MARK: - Terminal sign-in

    @Test func `should write a Terminal script that runs the login in the new folder and nowhere else`() {
        let call = SignInCall(cli: "grok", args: ["login"],
                              environment: ProcessEnvironment(unset: ["XAI_API_KEY"], set: ["HOME": "/Users/me/.aybar/accounts/grok/a b"]))
        let script = AccountSignIn.terminalScript(call, executable: "/opt/homebrew/bin/grok",
                                                  in: URL(fileURLWithPath: "/Users/me/.aybar/accounts/grok/a b"))
        #expect(script.contains("cd '/Users/me/.aybar/accounts/grok/a b' || exit 1"))
        #expect(script.contains("unset XAI_API_KEY"))
        #expect(script.contains("export HOME='/Users/me/.aybar/accounts/grok/a b'"))
        #expect(script.contains("'/usr/bin/script' '-q' 'sign-in.typescript' '/opt/homebrew/bin/grok' 'login' || status=$?"))
        #expect(script.hasSuffix("exit $status\n"))
    }

    @Test func `should add a folder whose vendor keeps no identity file, and name it by its folder until its usage does`() async throws {
        let folders = MockLoginFolders()
        given(folders).exists(.any).willReturn(true)
        let definition = try ProviderFactory.builtIn("meta-muse")
        let provider = Provider(definition: definition, settings: InMemoryProviderSettings(),
                                makeDataSource: { source, _ in DataSources.make(source, providerId: definition.id) }, folders: folders)
        let account = try await provider.accounts.finishSignIn(in: URL(fileURLWithPath: "/tmp/muse-work"))
        #expect(account.values["folder"] == URL(fileURLWithPath: "/tmp/muse-work").resolvingSymlinksInPath().path)
        #expect(account.madeBy == .signIn)
        #expect(account.accountEmail == nil)
    }

    @Test func `should refuse a folder that lacks the vendor's login file`() throws {
        let folders = MockLoginFolders()
        given(folders).exists(.any).willReturn(false)
        let definition = try ProviderFactory.builtIn("commandcode")
        let provider = Provider(definition: definition, settings: InMemoryProviderSettings(),
                                makeDataSource: { source, _ in DataSources.make(source, providerId: definition.id) }, folders: folders)
        #expect(throws: (any Error).self) { try provider.accounts.add(signedInAt: URL(fileURLWithPath: "/tmp/empty-home")) }
        #expect(provider.accounts.count == 1)
    }
}

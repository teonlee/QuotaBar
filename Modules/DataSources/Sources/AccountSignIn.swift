import Foundation
import Mockable

/// *Sign in with browser*: the vendor's own login command, run with the
/// environment that points it at a new folder of its own — what the
/// provider's `accounts.cli` says, filled with that folder.
public struct SignInCall: Sendable, Equatable {
    public let cli: String
    public let args: [String]
    public let statusArgs: [String]?
    /// Set to the folder, so the login lands there and nowhere else, and
    /// without the variables that would pick another way to sign in.
    public let environment: ProcessEnvironment
    /// Seconds to wait for the person to finish in the browser.
    public let timeout: TimeInterval

    public init(cli: String, args: [String], environment: ProcessEnvironment = ProcessEnvironment(), timeout: TimeInterval = 300,
                statusArgs: [String]? = nil) {
        self.statusArgs = statusArgs
        self.cli = cli
        self.args = args
        self.environment = environment
        self.timeout = timeout
    }
}

/// Why a sign-in did not give a login.
public enum SignInError: Error, Equatable, LocalizedError {
    case cliNotFound(String)
    case folderExists
    case didNotFinish
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .cliNotFound(let cli):
            "`\(cli)` wasn't found. Install it, or choose a folder you already signed in to."
        case .folderExists:
            "That folder already exists, so QuotaBar won't sign in there. Try again."
        case .didNotFinish:
            "Sign-in didn't finish. Try again and complete it in your browser."
        case .timedOut:
            "Sign-in timed out. Try again and complete it in your browser within five minutes."
        }
    }
}

/// Runs a login to the end: the process exits with a status, or is stopped
/// when the time is up (`SignInError.timedOut`) or the task is cancelled.
@Mockable
public protocol SignInProcess: Sendable {
    func run(executable: String, arguments: [String], environment: [String: String], directory: URL, timeout: TimeInterval) async throws -> Int32
}

/// Signs in to a vendor's CLI into a NEW folder AyBar makes (0700). The
/// folder is the whole result: whoever checks it next decides whether it holds
/// a login. Nothing is left behind when the login does not finish.
public struct AccountSignIn: Sendable {
    private let process: any SignInProcess
    private let folders: any LoginFolders
    private let locate: @Sendable (String) -> String?
    private let environment: @Sendable () -> [String: String]

    public init(
        process: any SignInProcess = FoundationSignInProcess(),
        folders: any LoginFolders = DiskLoginFolders(),
        locate: @escaping @Sendable (String) -> String? = { DataSources.locate($0) },
        environment: @escaping @Sendable () -> [String: String] = { ProcessInfo.processInfo.environment }
    ) {
        self.process = process
        self.folders = folders
        self.locate = locate
        self.environment = environment
    }

    public func signIn(_ call: SignInCall, into folder: URL) async throws {
        guard let executable = executable(for: call) else { throw SignInError.cliNotFound(call.cli) }
        guard !folders.exists(folder) else { throw SignInError.folderExists }
        try folders.create(folder)

        do {
            try await run(call, executable, in: folder)
        } catch {
            folders.delete(folder)
            throw error
        }
    }

    /// A login that asks questions in the terminal: a NEW folder (0700) and,
    /// in it, a script Terminal opens — the login pointed at the folder and
    /// nothing else. Nothing runs here; the person finishes it in Terminal.
    public func prepareInTerminal(_ call: SignInCall, into folder: URL) throws -> URL {
        guard let executable = executable(for: call) else { throw SignInError.cliNotFound(call.cli) }
        guard !folders.exists(folder) else { throw SignInError.folderExists }
        try folders.create(folder)
        let script = folder.appendingPathComponent("sign-in.command")
        do {
            try Data(Self.terminalScript(call, executable: executable, in: folder).utf8).write(to: script, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        } catch {
            folders.delete(folder)
            throw error
        }
        return script
    }

    /// What Terminal runs: into the folder, the variables set and unset,
    /// then the login itself — every value quoted so it arrives unchanged.
    /// `script(1)` records what the login prints while it keeps a real
    /// terminal to ask its questions on; the record (0600) becomes
    /// `sign-in.log` when it exits, for `TerminalSignInLog` to read. Each run
    /// starts a new record, and the script exits with the login's status.
    public static func terminalScript(_ call: SignInCall, executable: String, in folder: URL) -> String {
        let quoted: (String) -> String = { "'" + $0.replacingOccurrences(of: "'", with: #"'\''"#) + "'" }
        let names = Array(call.environment.set.keys) + call.environment.unset
        guard names.allSatisfy({ $0.wholeMatch(of: /[A-Za-z_][A-Za-z0-9_]*/) != nil }) else {
            return "#!/bin/sh\nexit 1\n"
        }
        let capture = quoted(TerminalSignInLog.captureName), log = quoted(TerminalSignInLog.logName)
        var lines = ["#!/bin/sh", "cd \(quoted(folder.path)) || exit 1"]
        lines += call.environment.unset.sorted().map { "unset \($0)" }
        lines += call.environment.set.sorted { $0.key < $1.key }.map { "export \($0.key)=\(quoted($0.value))" }
        lines.append("rm -f \(capture) \(log)")
        lines.append("(umask 077 && : > \(capture)) || exit 1")
        lines.append("status=0")
        lines.append((["/usr/bin/script", "-q", TerminalSignInLog.captureName, executable] + call.args).map(quoted).joined(separator: " ")
                     + " || status=$?")
        lines.append("mv -f \(capture) \(log) 2>/dev/null")
        lines.append("echo")
        lines.append(#"[ "$status" -eq 0 ] || echo "The sign-in exited with status $status.""#)
        lines.append("echo " + quoted("Done. Go back to QuotaBar and click “I've Signed In”."))
        lines.append("exit $status")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Signs in again in a folder this login already lives in — for a login
    /// whose session expired. The folder is kept whatever happens.
    public func signInAgain(_ call: SignInCall, in folder: URL) async throws {
        guard let executable = executable(for: call) else { throw SignInError.cliNotFound(call.cli) }
        guard folders.exists(folder) else { throw SignInError.didNotFinish }
        try await run(call, executable, in: folder)
    }

    /// The login, pointed at `folder` and nothing inherited that would pick
    /// another way in.
    private func run(_ call: SignInCall, _ executable: String, in folder: URL) async throws {
        var variables = environment()
        for name in call.environment.unset { variables.removeValue(forKey: name) }
        variables.merge(call.environment.set) { _, new in new }
        let status = try await process.run(executable: executable, arguments: call.args, environment: variables,
                                           directory: folder, timeout: call.timeout)
        try Task.checkCancellation()
        // A login's exit status is not the login: one can fail after the
        // token is saved (agy asks a question it has no terminal for). When
        // the CLI can say whether the folder is signed in, it decides.
        guard status == 0 || call.statusArgs != nil else { throw SignInError.didNotFinish }
        try await checkStatus(call, in: folder)
    }

    public func checkStatus(_ call: SignInCall, in folder: URL) async throws {
        guard let args = call.statusArgs else { return }
        let check = SignInCall(cli: call.cli, args: args, environment: call.environment, timeout: 15)
        try await signInAgain(check, in: folder)
    }

    /// The CLI the call names — a name on the PATH, or the path its
    /// provider's CLI location gave it.
    private func executable(for call: SignInCall) -> String? {
        locate(call.cli)
    }
}

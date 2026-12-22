import DataSources
import Foundation
import Testing

/// A Terminal sign-in that fails says why in Terminal; *I've Signed In*
/// shows that error — only the error, with no token in it — instead of a
/// guess.
@Suite
struct TerminalSignInLogTests {
    /// agy 1.6.1 when a personal plan needs Google's account verification:
    /// a spinner written over, colours, and the message wrapped over lines.
    private let agyOutput = "\u{1B}[?25l⠋ Waiting for sign-in…\r\u{1B}[2K✓ Sign-in complete\r\n"
        + "\u{1B}]0;agy login\u{07}"
        + "\u{1B}[31m✗ Error: Account verification is required for your personal Antigravity plan. Verify your\r\n"
        + "account to continue. Alternatively, select another available plan, or try signing in with a\r\n"
        + "different personal Google account. (https://accounts.google.com/signin/continue?sarp=1&scc=1"
        + "&plt=AKgnsbtXyz0123456789abcdefABCDEF0123456789&flowName=GlifWebSignIn)\u{1B}[0m\r\n"
        + "\r\n\u{1B}[?25h"

    @Test func `should show agy's account verification error as one message with its link`() {
        #expect(TerminalSignInLog.error(in: agyOutput) ==
            "Error: Account verification is required for your personal Antigravity plan. Verify your "
            + "account to continue. Alternatively, select another available plan, or try signing in with a "
            + "different personal Google account. (https://accounts.google.com/signin/continue?sarp=1&scc=1"
            + "&plt=AKgnsbtXyz0123456789abcdefABCDEF0123456789&flowName=GlifWebSignIn)")
    }

    @Test func `should show the last error when the login printed more than one`() {
        let output = "Error: browser didn't open\r\nRetrying…\r\n\u{1B}[1m× error: login cancelled\u{1B}[0m\r\n"
        #expect(TerminalSignInLog.error(in: output) == "error: login cancelled")
    }

    @Test func `should show a failure that isn't headed Error`() {
        let output = "Opening your browser…\r\n✗ Sign-in failed: access denied by your organisation\r\n"
        #expect(TerminalSignInLog.error(in: output) == "Sign-in failed: access denied by your organisation")
    }

    @Test func `should hide sign-in codes and tokens but keep the link usable`() {
        let output = "Error: could not finish https://example.com/cb?code=4/0AbCdEf&state=xyz123&scope=email"
            + "#access_token=ya29.a0Af&id_token=abc&refresh_token=1//0g&token=t0k&code_challenge=c1"
        #expect(TerminalSignInLog.error(in: output) ==
            "Error: could not finish https://example.com/cb?code=…&state=xyz123&scope=email"
            + "#access_token=…&id_token=…&refresh_token=…&token=…&code_challenge=c1")
    }

    @Test func `should hide long secret-looking strings`() {
        let hex = "0123456789abcdef0123456789abcdef01234567"
        let jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.c2lnbmF0dXJl"
        let base64 = "ya29+A0AfB/Xq9Lm2Np4Rs7Tv0Wx3Yz6Ab8Cd1Ef5Gh=="
        let output = "Error: bad key \(hex) from \(jwt) or \(base64) at https://accounts.google.com/v3/signin/identifier"
        #expect(TerminalSignInLog.error(in: output) == "Error: bad key … from … or … at https://accounts.google.com/v3/signin/identifier")
    }

    @Test func `should keep a long error to a readable length`() throws {
        let output = "Error: " + String(repeating: "word ", count: 50) + "\r\n" + String(repeating: "more words here ", count: 60)
        let error = try #require(TerminalSignInLog.error(in: output))
        #expect(error.count <= 601)
        #expect(error.hasSuffix("…"))
    }

    @Test func `should report nothing when the login printed no error`() {
        #expect(TerminalSignInLog.error(in: "") == nil)
        #expect(TerminalSignInLog.error(in: "\u{1B}[2K\rOpening your browser…\r\nSigned in as someone.\r\n") == nil)
    }

    // MARK: - The record on disk

    @Test func `should keep only the error once the attempt is checked`() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = folder.appendingPathComponent("sign-in.log")
        try Data(("token=SECRETabc123SECRETabc123SECRETabc123\r\n" + agyOutput).utf8).write(to: log)

        let error = TerminalSignInLog.take(from: folder)

        #expect(error?.hasPrefix("Error: Account verification is required") == true)
        let kept = try String(contentsOf: log, encoding: .utf8)
        #expect(kept == error)
        #expect(!kept.contains("SECRET"))
        #expect(try FileManager.default.attributesOfItem(atPath: log.path)[.posixPermissions] as? Int == 0o600)
        #expect(TerminalSignInLog.take(from: folder) == error)
    }

    @Test func `should remove a record that holds no error`() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = folder.appendingPathComponent("sign-in.log")
        try Data("Signed in.\r\n".utf8).write(to: log)

        #expect(TerminalSignInLog.take(from: folder) == nil)
        #expect(!FileManager.default.fileExists(atPath: log.path))
    }

    @Test func `should leave no record in a folder that holds a login`() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["sign-in.log", "sign-in.typescript"] {
            try Data("raw".utf8).write(to: folder.appendingPathComponent(name))
        }

        TerminalSignInLog.discard(in: folder)

        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    // MARK: - The script Terminal runs

    /// The login keeps a real terminal — it asks a question and reads one key
    /// in raw mode — while its output is recorded, and its exit status is the
    /// script's.
    @Test func `should record the Terminal login's output while it keeps its terminal and exit status`() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let login = folder.appendingPathComponent("fake-login")
        try Data("""
            #!/bin/sh
            for fd in 0 1 2; do if [ -t $fd ]; then printf 'tty%s ' $fd; fi; done; echo
            printf 'Select a plan: '
            old=$(stty -g); stty raw -echo; key=$(dd bs=1 count=1 2>/dev/null); stty "$old"
            echo "picked $key in $PWD as $PLAN_NAME"
            echo "Error: Account verification is required." >&2
            exit 3

            """.utf8).write(to: login)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: login.path)
        let call = SignInCall(cli: "fake", args: [], environment: ProcessEnvironment(set: ["PLAN_NAME": "it's mine"]))
        let script = folder.appendingPathComponent("sign-in.command")
        try Data(AccountSignIn.terminalScript(call, executable: login.path, in: folder).utf8).write(to: script)
        try Data("an earlier run".utf8).write(to: folder.appendingPathComponent("sign-in.log"))

        // A terminal for the script, and a person pressing 2 until it's done.
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/bin/sh")
        run.arguments = ["-c", #"(for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do printf 2; sleep 0.2; done) | /usr/bin/script -q /dev/null /bin/sh "$1""#,
                         "sh", script.path]
        let output = Pipe()
        run.standardOutput = output
        run.standardError = output
        try run.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + 30) { if run.isRunning { run.terminate() } }
        let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        run.waitUntilExit()

        #expect(run.terminationStatus == 3)
        #expect(printed.contains("tty0 tty1 tty2"))
        #expect(printed.contains("picked 2 in \(folder.path) as it's mine"))
        #expect(printed.contains("Done. Go back to QuotaBar"))
        let log = folder.appendingPathComponent("sign-in.log")
        #expect(TerminalSignInLog.error(in: try String(contentsOf: log, encoding: .utf8)) == "Error: Account verification is required.")
        #expect(try FileManager.default.attributesOfItem(atPath: log.path)[.posixPermissions] as? Int == 0o600)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("sign-in.typescript").path))
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sign-in-log-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}

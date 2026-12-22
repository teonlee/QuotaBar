import Foundation

/// What a Terminal sign-in said when it failed. `sign-in.command` records
/// the login through `script(1)` — so it keeps its real terminal — into the
/// attempt's folder; once the login exits the record is `sign-in.log`.
/// Reading it keeps only the error, redacted: the raw record never outlives
/// the check that reads it.
public enum TerminalSignInLog {
    /// The login's whole output while it runs.
    static let captureName = "sign-in.typescript"
    /// The finished record, and after a check only its error.
    static let logName = "sign-in.log"
    /// Longest error kept.
    static let cap = 600

    /// The error the finished login reported in `folder`, or `nil`. The raw
    /// record is replaced by that error alone (0600), or removed when it
    /// holds none. A login still running is left to finish.
    public static func take(from folder: URL) -> String? {
        let log = folder.appendingPathComponent(logName)
        guard let data = FileManager.default.contents(atPath: log.path) else { return nil }
        try? FileManager.default.removeItem(at: log)
        guard let error = error(in: String(decoding: data, as: UTF8.self)) else { return nil }
        FileManager.default.createFile(atPath: log.path, contents: Data(error.utf8), attributes: [.posixPermissions: 0o600])
        return error
    }

    /// Removes every record in `folder` — once it holds a login, or a login
    /// still running there would leave one behind.
    public static func discard(in folder: URL) {
        for name in [captureName, logName] {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// The last error in a terminal's output, its wrapped lines joined,
    /// token-like values replaced by "…"; `nil` when it says none.
    public static func error(in output: String) -> String? {
        let lines = plain(output).components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let start = lines.lastIndex { $0.firstMatch(of: errorLine) != nil }
            ?? lines.lastIndex { $0.firstMatch(of: troubleWord) != nil }
        guard let start else { return nil }

        var first = lines[start]
        if let match = first.firstMatch(of: errorLine) { first = String(first[match.range.upperBound...]) }
        else { first = String(first.trimmingPrefix(while: { !$0.isLetter && !$0.isNumber })) }
        var text = redacted(first)
        for line in lines[(start + 1)...].prefix(while: { !$0.isEmpty }) where text.count <= cap {
            text += " " + redacted(line)
        }
        if text.count > cap { text = String(text.prefix(cap)) + "…" }
        return text.isEmpty ? nil : text
    }

    /// `Error:` at the start, after any symbol (✗, ×, ⚠): the error is from
    /// `Error:` on.
    private static var errorLine: Regex<Substring> { /^[^\p{L}\p{N}]*(?=(?i:error:))/ }
    private static var troubleWord: Regex<Substring> { /(?i)\b(?:failed|error|required|denied)\b/ }

    /// The output as a person read it: no escape sequences, and of a line the
    /// terminal wrote over (`\r`), only what was left.
    static func plain(_ output: String) -> String {
        var text = output
            .replacing(/\x{1B}\][^\x{07}\x{1B}]*(?:\x{07}|\x{1B}\\)?/, with: "")   // OSC … BEL / ST
            .replacing(/\x{1B}[P_^X][^\x{1B}]*(?:\x{1B}\\)?/, with: "")            // DCS, APC, PM, SOS
            .replacing(/(?:\x{1B}\[|\x{9B})[0-?]*[ -\/]*[@-~]/, with: "")            // CSI
            .replacing(/\x{1B}[ -\/]*[0-~]?/, with: "")                              // the rest
            .replacing("\r\n", with: "\n")
        text = text.components(separatedBy: "\n")
            .map { $0.components(separatedBy: "\r").last(where: { !$0.isEmpty }) ?? "" }
            .joined(separator: "\n")
        var kept = String.UnicodeScalarView()
        kept.append(contentsOf: text.unicodeScalars.filter { $0 == "\n" || $0 == "\t" || !CharacterSet.controlCharacters.contains($0) })
        return String(kept)
    }

    /// Token-like values gone; a link stays a link the person can open.
    /// An https link keeps its own parameters (plt, state,
    /// code_challenge… — Google's verification link needs them), except the
    /// values of code, access_token, id_token, refresh_token and
    /// token. Outside a link, code, state, code_challenge,
    /// code_verifier and plt values, JWTs, and long base64 or hex runs
    /// become "…".
    static func redacted(_ line: String) -> String {
        var out = ""
        var rest = Substring(line)
        while let found = rest.firstRange(of: /https:\/\/[^\s"'<>]+/) {
            out += redactLoose(String(rest[..<found.lowerBound]))
            out += redactLink(String(rest[found]))
            rest = rest[found.upperBound...]
        }
        return out + redactLoose(String(rest))
    }

    /// A link: only credential values in its query or fragment are hidden.
    private static func redactLink(_ link: String) -> String {
        link.replacing(/(?i)([?&#](?:code|access_token|id_token|refresh_token|token)=)[^&#\s)"']*/) {
            "\($0.output.1)…"
        }
    }

    private static func redactLoose(_ text: String) -> String {
        text
            .replacing(/(?i)(\b(?:code|state|code_challenge|code_verifier|access_token|id_token|refresh_token|token|plt)=)[^&#\s)"']*/) {
                "\($0.output.1)…"
            }
            .replacing(/eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*/, with: "…")
            .replacing(/[A-Za-z0-9+\/_=-]{32,}/) { match in
                let run = match.output
                guard run.contains(where: \.isNumber), run.contains(where: \.isLetter) else { return String(run) }
                let longest = run.split(separator: "/").map(\.count).max() ?? 0
                let mixed = run.contains(where: \.isUppercase) && run.contains(where: \.isLowercase)
                return longest >= 32 || mixed || run.contains("+") || run.contains("/") || run.hasSuffix("=") ? "…" : String(run)
            }
    }
}

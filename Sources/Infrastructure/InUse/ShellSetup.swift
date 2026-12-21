import Domain
import Foundation

/// The shell lines behind *In use* (`ShellLines` on disk): a function per CLI that reads the login
/// chosen in AyBar (`~/.aybar/in-use/<provider>`, see
/// `LoginsInUse`) and starts the CLI on that folder. An empty record runs the
/// CLI exactly as before. The lines live between two markers, so installing
/// twice writes them once and removing takes out nothing else; fish gets a
/// file of its own.
public struct ShellSetup: ShellLines {
    static let begin = "# >>> aybar in-use >>>"
    static let end = "# <<< aybar in-use <<<"

    /// The markers and fish file from before the rename: an old block is
    /// replaced by *install* and taken out by *remove*. Shim: remove one
    /// release after the rename.
    static let legacyBegin = "# >>> tosun-bar in-use >>>"
    static let legacyEnd = "# <<< tosun-bar in-use <<<"
    var legacyFishFile: URL { home.appendingPathComponent(".config/fish/conf.d/tosun-bar-in-use.fish") }

    public let commands: [TerminalCommand]
    public let home: URL

    /// A CLI is wrapped once, however many products run it.
    public init(commands: [TerminalCommand], home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.commands = commands.reduce(into: []) { kept, command in
            if !kept.contains(where: { $0.name == command.name }) { kept.append(command) }
        }
        self.home = home
    }

    /// Where the lines go. Terminal on macOS starts bash as a login shell,
    /// which reads `.bash_profile`.
    public func file(for shell: LoginShell) -> URL {
        switch shell {
        case .zsh: home.appendingPathComponent(".zshrc")
        case .bash: home.appendingPathComponent(".bash_profile")
        case .fish: home.appendingPathComponent(".config/fish/conf.d/aybar-in-use.fish")
        }
    }

    public func isInstalled(_ shell: LoginShell) -> Bool {
        let files = shell == .fish ? [file(for: shell), legacyFishFile] : [file(for: shell)]
        return files.contains { url in
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            return text.contains(Self.begin) || text.contains(Self.legacyBegin)
        }
    }

    /// The lines, as the setup sheet shows them and `install` writes them.
    public func lines(for shell: LoginShell) -> String {
        let existing = (try? String(contentsOf: file(for: shell), encoding: .utf8)) ?? ""
        let body = commands.map { command -> String in
            let record = "$HOME/.aybar/in-use/\(command.name)"
            // The record holds the canonical folder. Compare directory identities
            // so a symlink to the native profile selects it too.
            let native = command.nativeFolder.flatMap { folder -> String? in
                guard folder.range(of: #"^~/[a-zA-Z0-9._/-]+$"#, options: .regularExpression) != nil else { return nil }
                return "$HOME" + folder.dropFirst()
            }
            let keys = command.environment.filter { $0.value == "{{account.folder}}" }.keys.sorted()
            if shell == .fish {
                let branch = native.map {
                    let flags = keys.map { "-u " + $0 }.joined(separator: " ")
                    return "if /bin/test \"$d\" -ef \"\($0)\"; /usr/bin/env \(flags) \(command.name) $argv; else "
                } ?? ""
                return """
                function \(command.name)
                    set -l d (cat "\(record)" 2>/dev/null)
                    \(branch)if test -n "$d"
                        \(command.assignments(folder: "$d", quoted: false)) command \(command.name) $argv
                    else
                        command \(command.name) $argv
                    end
                end
                """
            }
            // An alias always wins over a function, so one for this CLI is
            // replaced, and the function runs the program it named.
            let alias = Self.alias(command.name, in: existing.removingBlock())
            let program = alias ?? "command \(command.name)"
            let branch = native.map {
                "if [ \"$d\" -ef \"\($0)\" ]; then (unset \(keys.joined(separator: " ")); \(program) \"$@\"); elif"
            } ?? "if"
            return """
            \(alias == nil ? "" : "unalias \(command.name) 2>/dev/null\n")function \(command.name) {
              local d; d="$(cat "\(record)" 2>/dev/null)"
              \(branch) [ -n "$d" ]; then \(command.assignments(folder: "$d")) \(program) "$@"; else \(program) "$@"; fi
            }
            """
        }
        let names = commands.map(\.name).joined(separator: " and ")
        return """
        \(Self.begin)
        # QuotaBar → In use: new \(names) sessions start on the login chosen in QuotaBar.
        # Delete this block, or turn it off in QuotaBar's Settings, to go back.
        \(body.joined(separator: "\n"))
        \(Self.end)

        """
    }

    /// Writes the block, replacing any earlier one, and keeps the rest of the file.
    public func install(_ shell: LoginShell) throws {
        let url = file(for: shell)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let block = lines(for: shell)
        let rest = ((try? String(contentsOf: url, encoding: .utf8)) ?? "").removingBlock()
        let text = shell == .fish ? block : rest + (rest.isEmpty || rest.hasSuffix("\n") ? "" : "\n") + block
        try Data(text.utf8).write(to: url, options: .atomic)
        if shell == .fish { try? FileManager.default.removeItem(at: legacyFishFile) }
    }

    /// Takes the block out — and fish's own file with it.
    public func remove(_ shell: LoginShell) throws {
        let url = file(for: shell)
        if shell == .fish { try? FileManager.default.removeItem(at: legacyFishFile) }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        if shell == .fish {
            try FileManager.default.removeItem(at: url)
        } else {
            try Data(text.removingBlock().utf8).write(to: url, options: .atomic)
        }
    }

    /// The program an `alias name=…` line in `text` runs, the last one winning.
    static func alias(_ name: String, in text: String) -> String? {
        let pattern = #"(?m)^\s*alias\s+"# + NSRegularExpression.escapedPattern(for: name) + #"=(['"]?)(.+?)\1\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.matches(in: text, range: range).last,
              let value = Range(match.range(at: 2), in: text) else { return nil }
        return String(text[value])
    }
}

private extension String {
    /// The text without AyBar's block, nor one written before the rename.
    func removingBlock() -> String {
        removingBlock(ShellSetup.begin, ShellSetup.end).removingBlock(ShellSetup.legacyBegin, ShellSetup.legacyEnd)
    }

    private func removingBlock(_ begin: String, _ end: String) -> String {
        guard let start = range(of: begin),
              let end = range(of: end, range: start.upperBound..<endIndex) else { return self }
        var after = end.upperBound
        if after < endIndex, self[after] == "\n" { after = index(after: after) }
        return String(self[..<start.lowerBound] + self[after...])
    }
}

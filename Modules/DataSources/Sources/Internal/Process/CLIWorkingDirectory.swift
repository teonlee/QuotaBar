import Foundation

/// The dedicated directory every CLI fetch runs in.
///
/// Providers that gate on folder trust (Claude #44, Codex #267) prompt before
/// doing anything interactive. A CLI that inherits the app's cwd — usually
/// `/` when launched from Finder or at login — stalls on that prompt, so the
/// fetches run in this app-owned directory instead, where trust only needs to
/// be granted once and never blocks a refresh.
public enum CLIWorkingDirectory {
    /// Returns the app-data `AyBar/Probe` directory, creating it if needed.
    public static func resolve() -> URL {
        DataSources.cliWorkingDirectory()
    }
}

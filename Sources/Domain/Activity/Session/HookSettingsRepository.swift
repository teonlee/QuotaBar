import Quotas
import DataSources
import Providers
import Foundation

/// Constants for hook configuration
public enum HookConstants {
    /// Default port for the hook HTTP server
    public static let defaultPort: UInt16 = 19847

    /// Environment variable AyBar sets on the claude sessions it spawns
    /// itself (quota probes). The hook command AyBar installs checks it
    /// and exits without POSTing, so a background quota poll can't loop back
    /// through the user's hooks as a Claude session (#222).
    public static let probeEnvironmentKey = "AYBAR_PROBE"

    /// The probe flag's name before the rename, read by the hook when
    /// `AYBAR_PROBE` is unset. Shim: remove one release after the rename.
    public static let legacyProbeEnvironmentKey = "TOSUN_BAR_PROBE"

    /// HTTP header the installed hook command sends with the Claude Code
    /// process ID (Claude Code exports it to hooks as `CLAUDE_PID`). AyBar
    /// uses it to notice a session whose process died without a `SessionEnd`.
    public static let processIdHeader = "X-AyBar-Pid"

    /// HTTP header the installed hook command sends with one of the
    /// variables that say where a session runs (`TERM_PROGRAM`,
    /// `ITERM_SESSION_ID`, …), so a click can bring its terminal forward.
    public static func environmentHeader(_ variable: SessionTerminal.Variable) -> String {
        "X-AyBar-Env-\(variable.rawValue)"
    }
}

/// Settings repository for hook configuration.
/// Standalone protocol (not extending ProviderSettingsRepository) since hooks aren't a provider.
public protocol HookSettingsRepository: Sendable {
    /// Whether hooks are enabled
    func isHookEnabled() -> Bool

    /// Sets whether hooks are enabled
    func setHookEnabled(_ enabled: Bool)

    /// The port number for the hook HTTP server (0 = auto-assign)
    func hookPort() -> Int

    /// Sets the port number for the hook HTTP server
    func setHookPort(_ port: Int)
}

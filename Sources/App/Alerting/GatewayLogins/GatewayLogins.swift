import Foundation
import Observation
import Diagnostics

/// fork: *Gateway logins*: the ay-gateway logins a separate watcher checks
/// every few minutes and writes to `status.json`. AyBar only reads that
/// file: no network, no keychain. No file means no watcher, and the feature
/// stays silent.
struct GatewayLoginReport: Decodable, Equatable {
    var updated: Date
    var ok: Bool
    var items: [Item]

    struct Item: Decodable, Equatable, Identifiable {
        var id: String
        var kind: String
        var label: String
        var state: String
        var reason: String
        var hint: String?
        var since: Date?
        var expires: Date?

        /// The watcher's states that mean the login no longer works
        static let brokenStates: Set<String> = ["failing", "dead", "error"]

        var isBroken: Bool { Self.brokenStates.contains(state) }

        private enum CodingKeys: String, CodingKey {
            case id, kind, label, state, reason, hint, since, expires
        }

        init(id: String, kind: String = "probe", label: String, state: String, reason: String = "",
             hint: String? = nil, since: Date? = nil, expires: Date? = nil) {
            self.id = id
            self.kind = kind
            self.label = label
            self.state = state
            self.reason = reason
            self.hint = hint
            self.since = since
            self.expires = expires
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? ""
            label = try c.decodeIfPresent(String.self, forKey: .label) ?? id
            state = try c.decode(String.self, forKey: .state)
            reason = try c.decodeIfPresent(String.self, forKey: .reason) ?? ""
            hint = try c.decodeIfPresent(String.self, forKey: .hint).flatMap { $0.isEmpty ? nil : $0 }
            since = try c.decodeIfPresent(Double.self, forKey: .since).map(Date.init(timeIntervalSince1970:))
            expires = try c.decodeIfPresent(Double.self, forKey: .expires).map(Date.init(timeIntervalSince1970:))
        }
    }

    private enum CodingKeys: String, CodingKey { case updated, ok, items }

    init(updated: Date, ok: Bool, items: [Item]) {
        self.updated = updated
        self.ok = ok
        self.items = items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        updated = Date(timeIntervalSince1970: try c.decode(Double.self, forKey: .updated))
        ok = try c.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
    }
}

/// What the menu bar and the dropdown show about the gateway logins
enum GatewayLoginsState: Equatable {
    /// no readable file: nothing to say
    case silent
    /// the watcher stopped writing: a grey note, never a broken login
    case stale(lastUpdate: Date)
    /// a current report and the logins in it that are broken, maybe none
    case current(broken: [GatewayLoginReport.Item])

    /// A report older than this means the watcher is not running
    static let staleAfter: TimeInterval = 20 * 60

    static func reading(_ data: Data?, now: Date) -> GatewayLoginsState {
        guard let data, let report = try? JSONDecoder().decode(GatewayLoginReport.self, from: data) else {
            return .silent
        }
        if now.timeIntervalSince(report.updated) > staleAfter {
            return .stale(lastUpdate: report.updated)
        }
        return .current(broken: report.items.filter(\.isBroken))
    }

    var broken: [GatewayLoginReport.Item] {
        if case let .current(broken) = self { return broken }
        return []
    }
}

/// Re-reads the watcher's file on a fixed cadence. The file is a few hundred
/// bytes, so a plain read on the main actor is cheaper than a file watcher
@MainActor
@Observable
final class GatewayLogins {
    /// Only assigned when it changes, so an unchanged file never repaints
    private(set) var state: GatewayLoginsState = .silent

    @ObservationIgnored private let file: URL
    @ObservationIgnored private let legacyFile: URL?
    @ObservationIgnored private let interval: Duration
    @ObservationIgnored private var poll: Task<Void, Never>?

    static var defaultFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/ay-watch/status.json")
    }

    /// The watcher's file before it was renamed ay-watch, read only while the
    /// new one is missing. Shim: remove one release after the rename.
    static var legacyFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/tosun-auth-watch/status.json")
    }

    init(file: URL = GatewayLogins.defaultFile, legacyFile: URL? = GatewayLogins.legacyFile,
         interval: Duration = .seconds(30)) {
        self.file = file
        self.legacyFile = legacyFile
        self.interval = interval
    }

    var broken: [GatewayLoginReport.Item] { state.broken }

    func start() {
        guard poll == nil else { return }
        poll = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.refresh()
                try? await Task.sleep(for: self.interval)
            }
        }
    }

    func stop() {
        poll?.cancel()
        poll = nil
    }

    func refresh(now: Date = .now) {
        let data = (try? Data(contentsOf: file)) ?? legacyFile.flatMap { try? Data(contentsOf: $0) }
        let next = GatewayLoginsState.reading(data, now: now)
        guard next != state else { return }
        if case let .current(broken) = next, broken.count != state.broken.count {
            AppLog.monitor.info("Gateway logins broken: \(broken.count)")
        }
        state = next
    }
}

/// The gateway logins' sentences, as the menu bar and the dropdown print them
enum GatewayLoginWords {
    /// The tooltip line naming the broken logins, labels already masked
    static func tooltip(_ labels: [String]) -> String? {
        guard !labels.isEmpty else { return nil }
        return "\(labels.count == 1 ? "Login broken" : "Logins broken"): \(labels.joined(separator: ", "))"
    }

    /// "since 14:05" today, "since Dec 12, 14:05" before
    static func since(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        "since \(moment(date, now: now, calendar: calendar))"
    }

    static func stale(_ lastUpdate: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        "Login watch not reporting since \(moment(lastUpdate, now: now, calendar: calendar))"
    }

    /// HH:MM on a 24-hour clock, with the day when it is not today
    private static func moment(_ date: Date, now: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = calendar.isDate(date, inSameDayAs: now) ? "HH:mm" : "MMM d, HH:mm"
        return formatter.string(from: date)
    }
}

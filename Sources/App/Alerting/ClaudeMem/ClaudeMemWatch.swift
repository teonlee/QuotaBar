import Foundation
import Observation
import Diagnostics
import Domain

/// fork: where claude-mem's worker listens, read from claude-mem's own
/// settings file. Only the host and the port are read from it, nothing else
struct ClaudeMemWorker: Equatable {
    var host: String
    var port: Int

    static let fallback = ClaudeMemWorker(host: "127.0.0.1", port: 37777)

    static var defaultFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude-mem")
    }

    /// The worker the settings name, the default one for what they leave out
    static func reading(_ settings: Data?) -> ClaudeMemWorker {
        guard let settings,
              let json = try? JSONSerialization.jsonObject(with: settings) as? [String: Any] else { return fallback }
        let host = (json["CLAUDE_MEM_WORKER_HOST"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? fallback.host
        let port = (json["CLAUDE_MEM_WORKER_PORT"] as? String).flatMap(Int.init)
            ?? (json["CLAUDE_MEM_WORKER_PORT"] as? Int) ?? fallback.port
        return ClaudeMemWorker(host: host, port: port)
    }

    func url(_ path: String, window: String) -> URL? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = host
        components.port = port
        components.path = path
        components.queryItems = [URLQueryItem(name: "window", value: window)]
        return components.url
    }
}

/// fork: what the claude-mem card shows
enum ClaudeMemState: Equatable {
    /// claude-mem is not installed on this Mac: no card
    case absent
    /// the worker did not answer its usage endpoint
    case unreachable(since: Date)
    case answering(ClaudeMemReading)

    var health: ClaudeMemHealth? {
        switch self {
        case .absent: nil
        case .unreachable: .unreachable
        case .answering(let reading): reading.health
        }
    }
}

/// fork: one round of the worker's answers
struct ClaudeMemReading: Equatable {
    var lastHour: ClaudeMemUsage
    var lastDay: ClaudeMemUsage?
    /// `nil` while the worker has no metrics endpoint, or it failed
    var metrics: ClaudeMemMetrics?
    var gatewayShare: GatewayClientShare?
    var health: ClaudeMemHealth

    init(lastHour: ClaudeMemUsage, lastDay: ClaudeMemUsage?, metrics: ClaudeMemMetrics?,
         gatewayShare: GatewayClientShare?) {
        self.lastHour = lastHour
        self.lastDay = lastDay
        self.metrics = metrics
        self.gatewayShare = gatewayShare
        self.health = .assess(lastHour: lastHour, metrics: metrics)
    }
}

/// fork: the gateway's usage ledger, counted for claude-mem's share of
/// today's requests. Read through the same `UsageLog` the providers' usage
/// history uses, so a replayed line counts once; each log keeps what it read,
/// so a later round reads only what the gateway appended
struct GatewayLedger: Sendable {
    private let all: UsageLog
    private let claudeMem: UsageLog

    static let defaultFolder = "${LLM_ARCHIVE_USAGE:-~/.local/share/llm-archive/usage}"

    init(folder: String = GatewayLedger.defaultFolder,
         homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
         environment: @escaping @Sendable (String) -> String? = { ProcessInfo.processInfo.environment[$0] },
         now: @escaping @Sendable () -> Date = { Date() }) {
        func log(where condition: Match?) -> UsageLog {
            // without a session gap every record is a session, so a day's
            // session count is its request count
            let records = UsageLog.Records(files: "\(folder)/*.jsonl", where: condition, at: "$.at", id: ["$.id"],
                                           tokens: UsageLog.Tokens(input: "$.tokens.input", output: "$.tokens.output"))
            return DataSources.makeUsageLog(UsageLog.Definition(records: records), environment: environment,
                                            homeDirectory: homeDirectory, now: now)
        }
        all = log(where: nil)
        claudeMem = log(where: Match(path: "$.client", equals: .string("claude-mem")))
    }

    /// claude-mem's part of today's requests, `nil` when no line names it
    func shareToday() async -> GatewayClientShare? {
        async let mine = claudeMem.days(last: 1).last?.sessionCount ?? 0
        async let every = all.days(last: 1).last?.sessionCount ?? 0
        return GatewayClientShare.of(claudeMem: await mine, all: await every)
    }
}

/// fork: reads claude-mem's worker and the gateway ledger every minute. Only
/// local reads: no keychain, no credential
@MainActor
@Observable
final class ClaudeMemWatch {
    /// Only assigned when it changes, so an unchanged round never repaints
    private(set) var state: ClaudeMemState = .absent

    /// The worker's answer: its body and HTTP status
    typealias Fetch = @Sendable (URL) async throws -> (Data, Int)

    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private let ledger: GatewayLedger?
    @ObservationIgnored private let interval: Duration
    @ObservationIgnored private var poll: Task<Void, Never>?

    /// Never more often than this: claude-mem's worker is busy enough
    static let minimumInterval: Duration = .seconds(60)

    init(folder: URL = ClaudeMemWatch.defaultFolder, fetch: @escaping Fetch = ClaudeMemWatch.urlSession,
         ledger: GatewayLedger? = GatewayLedger(), interval: Duration = minimumInterval) {
        self.folder = folder
        self.fetch = fetch
        self.ledger = ledger
        self.interval = max(interval, Self.minimumInterval)
    }

    static var defaultFolder: URL { ClaudeMemWorker.defaultFolder }

    static let urlSession: Fetch = { url in
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = "GET"
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    func start() {
        guard poll == nil else { return }
        poll = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                try? await Task.sleep(for: self.interval)
            }
        }
    }

    func stop() {
        poll?.cancel()
        poll = nil
    }

    func refresh(now: Date = .now) async {
        guard FileManager.default.fileExists(atPath: folder.path) else {
            assign(.absent)
            return
        }
        let worker = ClaudeMemWorker.reading(try? Data(contentsOf: folder.appending(path: "settings.json")))
        guard let lastHour: ClaudeMemUsage = await read(worker.url("/api/llm-usage", window: "1h")) else {
            if case .unreachable = state { return }
            AppLog.monitor.info("claude-mem worker unreachable")
            assign(.unreachable(since: now))
            return
        }
        async let lastDay: ClaudeMemUsage? = read(worker.url("/api/llm-usage", window: "24h"))
        async let metrics: ClaudeMemMetrics? = read(worker.url("/api/metrics", window: "1h"))
        async let share = ledger?.shareToday()
        let reading = ClaudeMemReading(lastHour: lastHour, lastDay: await lastDay, metrics: await metrics,
                                       gatewayShare: await share)
        if reading.health.level != state.health?.level {
            AppLog.monitor.info("claude-mem health: \(String(describing: reading.health.level))")
        }
        assign(.answering(reading))
    }

    private func assign(_ next: ClaudeMemState) {
        guard next != state else { return }
        state = next
    }

    /// The endpoint's answer decoded, `nil` for no answer, an error status
    /// (a 404 is a worker without that endpoint yet) or a body it cannot read
    private func read<T: Decodable>(_ url: URL?) async -> T? {
        guard let url, let (data, status) = try? await fetch(url), (200..<300).contains(status) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}

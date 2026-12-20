import Foundation

/// fork: what claude-mem's worker answers on `/api/llm-usage`: the model
/// calls it made in a window, summed, grouped and bucketed. Every number the
/// worker may leave out reads 0, a latency it cannot give reads `nil`.
struct ClaudeMemUsage: Decodable, Equatable {
    var window: String
    var totals: Group
    var byModel: [Group]
    var byPurpose: [Group]
    var byEndpoint: [Group]
    var byProvider: [Group]

    /// The endpoint the worker calls first; every other key is a fallback
    static let primaryEndpoint = "primary"

    struct Group: Decodable, Equatable {
        var key: String
        var requests: Int
        var errors: Int
        var inputTokens: Int
        var outputTokens: Int
        var cacheReadTokens: Int
        var avgLatencyMs: Double?
        var errorsByOutcome: [String: Int]

        init(key: String = "", requests: Int = 0, errors: Int = 0, inputTokens: Int = 0, outputTokens: Int = 0,
             cacheReadTokens: Int = 0, avgLatencyMs: Double? = nil, errorsByOutcome: [String: Int] = [:]) {
            self.key = key
            self.requests = requests
            self.errors = errors
            self.inputTokens = inputTokens
            self.outputTokens = outputTokens
            self.cacheReadTokens = cacheReadTokens
            self.avgLatencyMs = avgLatencyMs
            self.errorsByOutcome = errorsByOutcome
        }

        private enum CodingKeys: String, CodingKey {
            case key, requests, errors, inputTokens, outputTokens, cacheReadTokens, avgLatencyMs, errorsByOutcome
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
            requests = try c.decodeIfPresent(Int.self, forKey: .requests) ?? 0
            errors = try c.decodeIfPresent(Int.self, forKey: .errors) ?? 0
            inputTokens = try c.decodeIfPresent(Int.self, forKey: .inputTokens) ?? 0
            outputTokens = try c.decodeIfPresent(Int.self, forKey: .outputTokens) ?? 0
            cacheReadTokens = try c.decodeIfPresent(Int.self, forKey: .cacheReadTokens) ?? 0
            avgLatencyMs = try c.decodeIfPresent(Double.self, forKey: .avgLatencyMs)
            errorsByOutcome = try c.decodeIfPresent([String: Int].self, forKey: .errorsByOutcome) ?? [:]
        }

        /// The share of requests that failed, `nil` without any request
        var errorRate: Double? {
            requests > 0 ? Double(errors) / Double(requests) : nil
        }
    }

    init(window: String, totals: Group, byModel: [Group] = [], byPurpose: [Group] = [],
         byEndpoint: [Group] = [], byProvider: [Group] = []) {
        self.window = window
        self.totals = totals
        self.byModel = byModel
        self.byPurpose = byPurpose
        self.byEndpoint = byEndpoint
        self.byProvider = byProvider
    }

    private enum CodingKeys: String, CodingKey {
        case window, totals, byModel, byPurpose, byEndpoint, byProvider
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        window = try c.decodeIfPresent(String.self, forKey: .window) ?? ""
        totals = try c.decode(Group.self, forKey: .totals)
        byModel = try c.decodeIfPresent([Group].self, forKey: .byModel) ?? []
        byPurpose = try c.decodeIfPresent([Group].self, forKey: .byPurpose) ?? []
        byEndpoint = try c.decodeIfPresent([Group].self, forKey: .byEndpoint) ?? []
        byProvider = try c.decodeIfPresent([Group].self, forKey: .byProvider) ?? []
    }

    /// The endpoints other than the primary one that served requests, most first
    var fallbackEndpoints: [Group] {
        byEndpoint.filter { $0.key != Self.primaryEndpoint && $0.requests > 0 }.sorted { $0.requests > $1.requests }
    }

    /// The share of requests a fallback endpoint served, `nil` without any request
    var fallbackShare: Double? {
        let all = byEndpoint.reduce(0) { $0 + $1.requests }
        guard all > 0 else { return nil }
        return Double(fallbackEndpoints.reduce(0) { $0 + $1.requests }) / Double(all)
    }
}

/// fork: what claude-mem's worker answers on `/api/metrics`: its process,
/// queue, Chroma link and the latency of each kind of operation
struct ClaudeMemMetrics: Decodable, Equatable {
    var uptimeSec: Double?
    var queue: Queue
    var chroma: Chroma
    var latency: [String: Latency]

    /// The latency keys the card reads
    enum Operation: String, CaseIterable {
        case semanticSearch = "search.semantic"
        case keywordFallback = "search.keyword_fallback"
        case chromaQuery = "chroma.query"
        case chromaWrite = "chroma.write"
        case hookIngest = "hook.ingest"
        case llmCall = "llm.call"
    }

    struct Queue: Decodable, Equatable {
        var queued: Int
        var held: Int
        var oldestQueuedAgeSec: Double?

        init(queued: Int = 0, held: Int = 0, oldestQueuedAgeSec: Double? = nil) {
            self.queued = queued
            self.held = held
            self.oldestQueuedAgeSec = oldestQueuedAgeSec
        }

        private enum CodingKeys: String, CodingKey { case queued, held, oldestQueuedAgeSec }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            queued = try c.decodeIfPresent(Int.self, forKey: .queued) ?? 0
            held = try c.decodeIfPresent(Int.self, forKey: .held) ?? 0
            oldestQueuedAgeSec = try c.decodeIfPresent(Double.self, forKey: .oldestQueuedAgeSec)
        }
    }

    struct Chroma: Decodable, Equatable {
        var mode: String
        var connected: Bool
        var pendingRows: Int
        var consecutiveFailures: Int

        /// claude-mem runs without Chroma on purpose: not connected, not a failure
        static let disabledMode = "disabled"

        var isDisabled: Bool { mode == Self.disabledMode }

        init(mode: String = "", connected: Bool = true, pendingRows: Int = 0, consecutiveFailures: Int = 0) {
            self.mode = mode
            self.connected = connected
            self.pendingRows = pendingRows
            self.consecutiveFailures = consecutiveFailures
        }

        private enum CodingKeys: String, CodingKey { case mode, connected, pendingRows, consecutiveFailures }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            mode = try c.decodeIfPresent(String.self, forKey: .mode) ?? ""
            connected = try c.decodeIfPresent(Bool.self, forKey: .connected) ?? true
            pendingRows = try c.decodeIfPresent(Int.self, forKey: .pendingRows) ?? 0
            consecutiveFailures = try c.decodeIfPresent(Int.self, forKey: .consecutiveFailures) ?? 0
        }
    }

    struct Latency: Decodable, Equatable {
        var count: Int
        var errors: Int
        var p95Ms: Double?

        init(count: Int = 0, errors: Int = 0, p95Ms: Double? = nil) {
            self.count = count
            self.errors = errors
            self.p95Ms = p95Ms
        }

        private enum CodingKeys: String, CodingKey { case count, errors, p95Ms }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 0
            errors = try c.decodeIfPresent(Int.self, forKey: .errors) ?? 0
            p95Ms = try c.decodeIfPresent(Double.self, forKey: .p95Ms)
        }
    }

    init(uptimeSec: Double? = nil, queue: Queue = Queue(), chroma: Chroma = Chroma(), latency: [String: Latency] = [:]) {
        self.uptimeSec = uptimeSec
        self.queue = queue
        self.chroma = chroma
        self.latency = latency
    }

    private enum CodingKeys: String, CodingKey { case uptimeSec, queue, chroma, latency }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uptimeSec = try c.decodeIfPresent(Double.self, forKey: .uptimeSec)
        queue = try c.decodeIfPresent(Queue.self, forKey: .queue) ?? Queue()
        chroma = try c.decodeIfPresent(Chroma.self, forKey: .chroma) ?? Chroma()
        latency = try c.decodeIfPresent([String: Latency].self, forKey: .latency) ?? [:]
    }

    func latency(_ operation: Operation) -> Latency? { latency[operation.rawValue] }
}

/// fork: claude-mem's part of the requests the gateway served today, read
/// from the gateway's usage ledger. Only lines that name their `client`
/// count toward it, so it says nothing until the gateway writes the field.
struct GatewayClientShare: Equatable {
    var claudeMem: Int
    var all: Int

    /// `nil` when no request today named claude-mem: the ledger has no
    /// `client` field yet, or claude-mem sent nothing
    static func of(claudeMem: Int, all: Int) -> GatewayClientShare? {
        guard claudeMem > 0, all > 0 else { return nil }
        return GatewayClientShare(claudeMem: claudeMem, all: all)
    }

    var fraction: Double { Double(claudeMem) / Double(all) }
}

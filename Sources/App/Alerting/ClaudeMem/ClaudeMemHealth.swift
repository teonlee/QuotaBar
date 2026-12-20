import Foundation

/// fork: every line past which the claude-mem card turns amber or red, in
/// one place
enum ClaudeMemThresholds {
    /// Red above this share of failed model calls in the last hour
    static let maxErrorRate = 0.20
    /// Amber above this many queued observations
    static let maxQueued = 200
    /// Amber when the oldest queued observation waited longer than this
    static let maxOldestQueuedAge: TimeInterval = 30 * 60
    /// Amber above this share of the last hour's requests served by a fallback endpoint
    static let maxFallbackShare = 0.10
    /// Amber when a semantic search's p95 is slower than this
    static let maxSearchP95Ms = 3_000.0
}

/// fork: how claude-mem is doing, and why when it is not fine. Decided here
/// only, from the worker's two answers; the card colours what it is told
struct ClaudeMemHealth: Equatable {
    enum Level: Int, Comparable {
        case ok, warning, critical
        static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    enum Reason: Equatable {
        case unreachable
        case chromaDisconnected
        case highErrorRate(Double)
        case queueDeep(Int)
        case queueOld(TimeInterval)
        case keywordFallback(Int)
        case fallbackEndpoint(Double)
        case slowSearch(Double)

        var level: Level {
            switch self {
            case .unreachable, .chromaDisconnected, .highErrorRate: .critical
            case .queueDeep, .queueOld, .keywordFallback, .fallbackEndpoint, .slowSearch: .warning
            }
        }
    }

    let reasons: [Reason]

    var level: Level { reasons.map(\.level).max() ?? .ok }

    /// The health of a worker that answered: `lastHour` from its usage over
    /// the last hour, `metrics` when it has the metrics endpoint
    static func assess(lastHour: ClaudeMemUsage, metrics: ClaudeMemMetrics?) -> ClaudeMemHealth {
        typealias T = ClaudeMemThresholds
        var reasons: [Reason] = []
        if let metrics, !metrics.chroma.connected, !metrics.chroma.isDisabled {
            reasons.append(.chromaDisconnected)
        }
        if let rate = lastHour.totals.errorRate, rate > T.maxErrorRate {
            reasons.append(.highErrorRate(rate))
        }
        if let metrics {
            if metrics.queue.queued > T.maxQueued {
                reasons.append(.queueDeep(metrics.queue.queued))
            }
            if let age = metrics.queue.oldestQueuedAgeSec, age > T.maxOldestQueuedAge {
                reasons.append(.queueOld(age))
            }
            if let fallback = metrics.latency(.keywordFallback), fallback.count > 0 {
                reasons.append(.keywordFallback(fallback.count))
            }
        }
        if let share = lastHour.fallbackShare, share > T.maxFallbackShare {
            reasons.append(.fallbackEndpoint(share))
        }
        if let p95 = metrics?.latency(.semanticSearch)?.p95Ms, p95 > T.maxSearchP95Ms {
            reasons.append(.slowSearch(p95))
        }
        return ClaudeMemHealth(reasons: reasons.sorted { $0.level > $1.level })
    }

    static let unreachable = ClaudeMemHealth(reasons: [.unreachable])
}

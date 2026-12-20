import Foundation

/// fork: the claude-mem card's sentences and numbers, as it prints them
enum ClaudeMemWords {
    /// "1.2M", "98K", "500"
    static func tokens(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
        if count >= 1_000 { return String(format: "%.0fK", Double(count) / 1_000) }
        return "\(count)"
    }

    /// "420 ms" under a second, "6.1 s" above
    static func latency(_ ms: Double) -> String {
        ms < 1_000 ? "\(Int(ms.rounded())) ms" : String(format: "%.1f s", ms / 1_000)
    }

    /// "45s", "14m", "1h 9m", "3d 4h"
    static func age(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        if s < 60 { return "\(s)s" }
        if s < 3_600 { return "\(s / 60)m" }
        if s < 86_400 { return "\(s / 3_600)h \(s / 60 % 60)m" }
        return "\(s / 86_400)d \(s / 3_600 % 24)h"
    }

    /// "34%"; under one percent shows "<1%" rather than a misleading 0
    static func percent(_ fraction: Double) -> String {
        let value = fraction * 100
        if value > 0, value < 1 { return "<1%" }
        return "\(Int(value.rounded()))%"
    }

    /// "rate limited", from the worker's `rate_limited`
    static func outcome(_ key: String) -> String {
        key.replacingOccurrences(of: "_", with: " ")
    }

    /// "412 req · 9 err · 6.1 s avg"
    static func traffic(_ group: ClaudeMemUsage.Group) -> String {
        var parts = ["\(group.requests) req", "\(group.errors) err"]
        if let avg = group.avgLatencyMs { parts.append("\(latency(avg)) avg") }
        return parts.joined(separator: " · ")
    }

    /// "rate limited 7, unavailable 2", most first
    static func errorBreakdown(_ group: ClaudeMemUsage.Group) -> String? {
        let outcomes = group.errorsByOutcome.filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        guard !outcomes.isEmpty else { return nil }
        return outcomes.map { "\(outcome($0.key)) \($0.value)" }.joined(separator: ", ")
    }

    /// "5.1M in · 98K out · 4.3M cache read"
    static func tokenLine(_ group: ClaudeMemUsage.Group) -> String {
        "\(tokens(group.inputTokens)) in · \(tokens(group.outputTokens)) out · \(tokens(group.cacheReadTokens)) cache read"
    }

    /// "observation 380 · summary 30", the `limit` busiest
    static func top(_ groups: [ClaudeMemUsage.Group], limit: Int = 3) -> String? {
        let busiest = groups.filter { $0.requests > 0 }.sorted { $0.requests > $1.requests }.prefix(limit)
        guard !busiest.isEmpty else { return nil }
        return busiest.map { "\($0.key.isEmpty ? "unnamed" : $0.key) \($0.requests)" }.joined(separator: " · ")
    }

    /// "105 queued · 64 held · oldest 14m"
    static func queue(_ queue: ClaudeMemMetrics.Queue) -> String {
        var parts = ["\(queue.queued) queued", "\(queue.held) held"]
        if let age = queue.oldestQueuedAgeSec, queue.queued > 0 { parts.append("oldest \(self.age(age))") }
        return parts.joined(separator: " · ")
    }

    /// "remote · connected · 0 pending"
    static func chroma(_ chroma: ClaudeMemMetrics.Chroma) -> String {
        if chroma.isDisabled { return chroma.mode }
        var parts: [String] = []
        if !chroma.mode.isEmpty { parts.append(chroma.mode) }
        parts.append(chroma.connected ? "connected" : "disconnected")
        parts.append("\(chroma.pendingRows) pending")
        if chroma.consecutiveFailures > 0 { parts.append("\(chroma.consecutiveFailures) failures") }
        return parts.joined(separator: " · ")
    }

    /// The p95 of each operation the card watches, "-" for one without a value
    static let p95Operations: [(ClaudeMemMetrics.Operation, String)] = [
        (.semanticSearch, "search"), (.chromaWrite, "chroma write"), (.llmCall, "llm"), (.hookIngest, "ingest"),
    ]

    static func p95(_ metrics: ClaudeMemMetrics) -> String {
        p95Operations.map { operation, label in
            "\(label) \(metrics.latency(operation)?.p95Ms.map(latency) ?? "-")"
        }.joined(separator: " · ")
    }

    /// "claude-mem 34% of 13,409 today"
    static func gatewayShare(_ share: GatewayClientShare) -> String {
        "claude-mem \(percent(share.fraction)) of \(share.all.formatted()) today"
    }

    /// "fallback 12% (backup 9, local 3)"
    static func fallback(_ usage: ClaudeMemUsage) -> String? {
        let fallbacks = usage.fallbackEndpoints
        guard !fallbacks.isEmpty, let share = usage.fallbackShare else { return nil }
        let names = fallbacks.map { "\($0.key) \($0.requests)" }.joined(separator: ", ")
        return "\(percent(share)) (\(names))"
    }

    /// The sentence a reason prints, worst first on the card
    static func reason(_ reason: ClaudeMemHealth.Reason) -> String {
        switch reason {
        case .unreachable: "Worker not answering"
        case .chromaDisconnected: "Chroma disconnected"
        case .highErrorRate(let rate): "\(percent(rate)) of model calls failed in the last hour"
        case .queueDeep(let queued): "\(queued) observations queued"
        case .queueOld(let age): "Oldest queued observation waiting \(self.age(age))"
        case .keywordFallback(let count): "Keyword search fallback used \(count)× in the last hour"
        case .fallbackEndpoint(let share): "Fallback endpoint served \(percent(share)) of the last hour"
        case .slowSearch(let p95): "Semantic search p95 \(latency(p95))"
        }
    }

    /// "not answering since 14:05"
    static func unreachable(since date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        "Worker not answering since \(GatewayLoginWords.since(date, now: now, calendar: calendar).dropFirst("since ".count))"
    }
}

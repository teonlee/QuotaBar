import SwiftUI

/// fork: the dropdown's claude-mem card. A dot that says how the worker is
/// doing, the reasons when it is not fine, then its model usage, queue,
/// Chroma link and latencies. Nothing when claude-mem is not installed
struct ClaudeMemCard: View {
    @Environment(ClaudeMemWatch.self) private var watch
    @Environment(\.appTheme) private var theme

    var body: some View {
        switch watch.state {
        case .absent:
            EmptyView()
        case let .unreachable(since):
            card(level: .critical) {
                Text(ClaudeMemWords.unreachable(since: since))
                    .popoverFont(10)
                    .foregroundStyle(theme.statusCritical)
            }
        case let .answering(reading):
            card(level: reading.health.level, uptime: reading.metrics?.uptimeSec) {
                details(reading)
            }
        }
    }

    private func color(_ level: ClaudeMemHealth.Level) -> Color {
        switch level {
        case .ok: theme.statusHealthy
        case .warning: theme.statusWarning
        case .critical: theme.statusCritical
        }
    }

    private func card<Content: View>(level: ClaudeMemHealth.Level, uptime: Double? = nil,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(color(level))
                    .frame(width: 8, height: 8)
                    .accessibilityLabel(String(describing: level))
                Text("claude-mem")
                    .popoverFont(11, weight: .bold)
                    .foregroundStyle(theme.textPrimary)
                Spacer(minLength: 4)
                if let uptime {
                    Text("up \(ClaudeMemWords.age(uptime))")
                        .popoverFont(10)
                        .foregroundStyle(theme.textTertiary)
                }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(tint(level)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(border(level), lineWidth: 1))
    }

    private func tint(_ level: ClaudeMemHealth.Level) -> Color {
        switch level {
        case .warning, .critical: color(level).opacity(0.12)
        case .ok: theme.glassBackground
        }
    }

    private func border(_ level: ClaudeMemHealth.Level) -> Color {
        switch level {
        case .warning, .critical: color(level).opacity(0.6)
        case .ok: theme.glassBorder
        }
    }

    @ViewBuilder
    private func details(_ reading: ClaudeMemReading) -> some View {
        ForEach(Array(reading.health.reasons.enumerated()), id: \.offset) { _, reason in
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: reason.level == .critical ? "exclamationmark.triangle.fill" : "exclamationmark.circle")
                Text(ClaudeMemWords.reason(reason))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .popoverFont(10, weight: .semibold)
            .foregroundStyle(color(reason.level))
        }
        row("1h", ClaudeMemWords.traffic(reading.lastHour.totals))
        if let lastDay = reading.lastDay {
            row("24h", ClaudeMemWords.traffic(lastDay.totals))
            if let breakdown = ClaudeMemWords.errorBreakdown(lastDay.totals) {
                row("errors", breakdown)
            }
            row("tokens", ClaudeMemWords.tokenLine(lastDay.totals))
            if let models = ClaudeMemWords.top(lastDay.byModel) {
                row("models", models)
            }
            if let purposes = ClaudeMemWords.top(lastDay.byPurpose) {
                row("purposes", purposes)
            }
        }
        if let fallback = ClaudeMemWords.fallback(reading.lastHour) {
            row("fallback", fallback, tone: theme.statusWarning)
        }
        if let metrics = reading.metrics {
            row("queue", ClaudeMemWords.queue(metrics.queue))
            row("chroma", ClaudeMemWords.chroma(metrics.chroma))
            row("p95", ClaudeMemWords.p95(metrics))
        }
        if let share = reading.gatewayShare {
            row("gateway", ClaudeMemWords.gatewayShare(share))
        }
    }

    private func row(_ label: String, _ value: String, tone: Color? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .popoverFont(10)
                .foregroundStyle(theme.textTertiary)
                .frame(width: 52, alignment: .leading)
            Text(value)
                .popoverFont(10)
                .foregroundStyle(tone ?? theme.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

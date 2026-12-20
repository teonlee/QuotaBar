import AppKit
import SwiftUI

/// fork: the dropdown's top card for *Gateway logins*. A red card listing the
/// broken logins, a grey line while the watcher is not reporting, nothing
/// otherwise
struct GatewayLoginsCard: View {
    @Environment(GatewayLogins.self) private var gatewayLogins
    @Environment(\.appTheme) private var theme
    private var settings: AppSettings { .shared }

    var body: some View {
        switch gatewayLogins.state {
        case .silent:
            EmptyView()
        case let .stale(lastUpdate):
            staleNote(lastUpdate)
        case let .current(broken):
            if !broken.isEmpty {
                brokenCard(broken)
            }
        }
    }

    private func staleNote(_ lastUpdate: Date) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "clock.badge.questionmark")
            Text(GatewayLoginWords.stale(lastUpdate))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .popoverFont(10)
        .foregroundStyle(theme.textTertiary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(theme.glassBackground))
    }

    private func brokenCard(_ broken: [GatewayLoginReport.Item]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(broken.count == 1 ? "Gateway login broken" : "\(broken.count) gateway logins broken")
                    .popoverFont(11, weight: .bold)
            }
            .foregroundStyle(theme.statusCritical)
            ForEach(broken) { item in
                row(item)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(theme.statusCritical.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.statusCritical.opacity(0.7), lineWidth: 1))
    }

    private func row(_ item: GatewayLoginReport.Item) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(settings.shown(item.label))
                    .popoverFont(11, weight: .semibold)
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if let since = item.since {
                    Text(GatewayLoginWords.since(since))
                        .popoverFont(10)
                        .foregroundStyle(theme.textTertiary)
                }
            }
            if !item.reason.isEmpty {
                Text(settings.shown(item.reason))
                    .popoverFont(10)
                    .foregroundStyle(theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let hint = item.hint {
                HStack(spacing: 4) {
                    Text(hint)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(theme.textPrimary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(hint, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .popoverFont(10)
                            .foregroundStyle(theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("Copy \(hint)")
                    .accessibilityLabel("Copy \(hint)")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 5).fill(theme.glassBackground))
            }
        }
    }
}

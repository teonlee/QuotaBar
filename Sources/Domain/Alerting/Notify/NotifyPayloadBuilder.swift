import Quotas
import Foundation

/// Builds both Notify tiles and the single-window gauge from the current lineup.
public struct NotifyPayloadBuilder: Sendable {
    public static let defaultTitle = "QuotaBar"

    private let title: String

    public init(title: String = NotifyPayloadBuilder.defaultTitle) {
        self.title = title
    }

    public func payload(
        readings: [NotifyQuotaReading],
        gaugeSelection: NotifyGaugeSelection = .automatic,
        includesTile: Bool = true,
        includesGauge: Bool = true,
        includesScreenTile: Bool = true,
        statusPolicy: StatusPolicy = .absolute
    ) -> NotifyPayload {
        let ordered = Self.ordered(readings, under: statusPolicy)
        guard let headline = ordered.first else { return .empty }

        var seen: Set<AccountKey> = []
        let accounts = readings.filter { seen.insert(AccountKey($0)).inserted }
        let labels = Self.labels(for: accounts)
        let limiting = Dictionary(ordered.map { (AccountKey($0), $0) }, uniquingKeysWith: { first, _ in first })
        let metrics = accounts.prefix(NotifyLimits.metricCount).compactMap { reading -> NotifyMetric? in
            let key = AccountKey(reading)
            guard let quota = limiting[key]?.quota, let label = labels[key] else { return nil }
            return NotifyMetric(
                label: label,
                value: Self.headlineValue(for: quota),
                unit: Self.unit(for: quota),
                tintHex: quota.status(under: statusPolicy).notifyTintHex
            )
        }

        let tile = includesTile || includesScreenTile ? NotifyTile(
            title: title,
            body: Self.summary(for: headline, account: labels[AccountKey(headline)] ?? headline.providerName),
            symbolName: NotifySymbol.quota,
            tintHex: headline.quota.status(under: statusPolicy).notifyTintHex,
            progress: Self.progress(for: ordered),
            trailing: headline.quota.compactResetTime,
            metrics: metrics
        ) : nil
        return NotifyPayload(
            tile: includesTile ? tile : nil,
            gauge: includesGauge
                ? gauge(ordered: ordered, headline: headline, labels: labels, selection: gaugeSelection, policy: statusPolicy)
                : nil,
            screenTile: includesScreenTile ? tile : nil
        )
    }

    private enum AccountKey: Hashable {
        case known(product: String, identity: String)
        case lineup(String)

        init(_ reading: NotifyQuotaReading) {
            let identity = reading.accountIdentity?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let identity, !identity.isEmpty {
                self = .known(product: reading.productId, identity: identity)
            } else {
                self = .lineup(reading.providerId)
            }
        }
    }

    private static func labels(for accounts: [NotifyQuotaReading]) -> [AccountKey: String] {
        let byProduct = Dictionary(grouping: accounts, by: \.productId)
        let limit = NotifyLimits.metricLabelLength
        var used: Set<String> = []
        var labels: [AccountKey: String] = [:]
        for account in accounts {
            let product = NotifyLimits.text(account.providerName, maximum: limit) ?? String(account.productId.prefix(limit))
            let detail = byProduct[account.productId, default: []].count > 1 ? shortIdentifier(for: account) : nil
            let base = detail.map { "\(product.prefix(12)) \($0)" } ?? product
            var label = String(base.prefix(limit))
            var serial = 2
            while !used.insert(label.lowercased()).inserted {
                let suffix = " \(serial)"
                label = String(base.prefix(limit - suffix.count)) + suffix
                serial += 1
            }
            labels[AccountKey(account)] = label
        }
        return labels
    }

    private static func shortIdentifier(for account: NotifyQuotaReading) -> String? {
        let addedPrefix = account.productId + "."
        let addedId = account.providerId.hasPrefix(addedPrefix) ? String(account.providerId.dropFirst(addedPrefix.count)) : nil
        for candidate in [account.accountLabel, account.accountIdentity, addedId] {
            let short = candidate?.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init)
            if let short = NotifyLimits.text(short, maximum: 11) { return short }
        }
        return nil
    }

    /// The row follows lineup order. This ranking selects each limiting window
    /// and the overall headline, including windows outside the six cells.
    static func ordered(_ readings: [NotifyQuotaReading], under policy: StatusPolicy = .absolute) -> [NotifyQuotaReading] {
        readings.sorted { left, right in
            let leftStatus = left.quota.status(under: policy)
            let rightStatus = right.quota.status(under: policy)
            if leftStatus != rightStatus { return leftStatus > rightStatus }
            if left.quota.percentRemaining != right.quota.percentRemaining {
                return left.quota.percentRemaining < right.quota.percentRemaining
            }
            return (left.providerName, left.quota.quotaType.quotaKey, left.providerId,
                    headlineValue(for: left.quota), left.quota.resetsAt ?? .distantFuture)
                < (right.providerName, right.quota.quotaType.quotaKey, right.providerId,
                   headlineValue(for: right.quota), right.quota.resetsAt ?? .distantFuture)
        }
    }

    // MARK: - Gauge

    private func gauge(
        ordered: [NotifyQuotaReading],
        headline: NotifyQuotaReading,
        labels: [AccountKey: String],
        selection: NotifyGaugeSelection,
        policy: StatusPolicy
    ) -> NotifyGauge? {
        let shown = Self.selected(from: ordered, selection: selection) ?? headline

        return NotifyGauge(
            title: title,
            value: Self.headlineValue(for: shown.quota),
            unit: Self.unit(for: shown.quota),
            detail: Self.gaugeDetail(for: shown, account: labels[AccountKey(shown)] ?? shown.providerName),
            symbolName: NotifySymbol.quota,
            tintHex: shown.quota.status(under: policy).notifyTintHex,
            progress: shown.quota.isDollarBased ? nil : shown.quota.percentRemaining
        )
    }

    /// The reading the user asked the gauge to show, or nil when the selection
    /// is automatic or names a window that is no longer reporting.
    static func selected(
        from readings: [NotifyQuotaReading],
        selection: NotifyGaugeSelection
    ) -> NotifyQuotaReading? {
        guard !selection.isAutomatic else { return nil }
        return readings.first {
            $0.providerId == selection.providerId
                && $0.quota.quotaType.quotaKey == selection.quotaKey
        }
    }

    // MARK: - Words and numbers

    /// The quota's short label: its stated window ("5h", "7d"), else its name.
    static func windowLabel(for quota: UsageQuota) -> String {
        QuotaLabel(quota).short
    }

    /// A percentage as a bare integer, or the formatted balance for a quota
    /// measured in money rather than percent.
    static func headlineValue(for quota: UsageQuota) -> String {
        if let balance = quota.formattedDollarRemaining { return balance }
        return "\(Int(quota.percentRemaining.rounded()))"
    }

    static func unit(for quota: UsageQuota) -> String? {
        quota.isDollarBased ? nil : "%"
    }

    /// "Claude 5h, 42% left, resets in 2:14". The tile's body line, which the
    /// gateway shows only when there are no metrics to put in its place, so it
    /// has to carry the number itself.
    static func summary(for reading: NotifyQuotaReading, account: String) -> String {
        var parts = ["\(account) \(Self.windowLabel(for: reading.quota))"]

        if let balance = reading.quota.formattedDollarRemaining {
            parts.append("\(balance) left")
        } else {
            parts.append("\(Int(reading.quota.percentRemaining.rounded()))% left")
        }

        if let resets = reading.quota.compactResetTime {
            parts.append(resets == "soon" ? "resets soon" : "resets in \(resets)")
        }

        return parts.joined(separator: ", ")
    }

    /// "Claude 5h, resets in 2:14". The widget's quieter line, which sits next
    /// to a headline value that already shows the percentage, so repeating it
    /// here would waste the one short line the widget has.
    static func gaugeDetail(for reading: NotifyQuotaReading, account: String) -> String {
        var parts = ["\(account) \(Self.windowLabel(for: reading.quota))"]

        if let resets = reading.quota.compactResetTime {
            parts.append(resets == "soon" ? "resets soon" : "resets in \(resets)")
        }

        return parts.joined(separator: ", ")
    }

    /// The bar on the tile. Money-based quotas have no percentage to draw, so
    /// the bar falls through to the worst quota that does have one rather than
    /// disappearing whenever a credit balance happens to be the headline.
    static func progress(for ordered: [NotifyQuotaReading]) -> Double? {
        ordered.first { !$0.quota.isDollarBased }?.quota.percentRemaining
    }
}

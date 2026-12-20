import Domain

extension QuotaMonitor {
    /// Reads the visible quota windows in the same lineup order as the popover.
    /// All state comes from the observation graph, so account and quota
    /// changes can reach the phone without a separate cache.
    func notifyReadings() -> [NotifyQuotaReading] {
        lineup.flatMap { account in
            let name = product(of: account)?.name ?? account.providerId
            let identity = account.accountEmail
            let label = account.label
            return (usage(of: account)?.quotas ?? []).map { quota in
                NotifyQuotaReading(
                    providerId: account.id,
                    providerName: name,
                    productId: account.providerId,
                    accountIdentity: identity,
                    accountLabel: label,
                    quota: quota
                )
            }
        }
    }
}

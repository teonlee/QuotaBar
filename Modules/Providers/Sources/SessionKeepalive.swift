import DataSources
import Diagnostics
import Foundation

/// Keeps configured CLI sessions usable independently of quota polling.
@MainActor
public final class SessionKeepalive {
    private let providers: Providers
    private var loop: Task<Void, Never>?

    public init(providers: Providers) {
        self.providers = providers
    }

    deinit { loop?.cancel() }

    public func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(60))
                while !Task.isCancelled {
                    guard self != nil else { return }
                    await self?.check()
                    try await Task.sleep(for: .seconds(45 * 60))
                }
            } catch {
                // Cancellation ends the app-lifetime loop.
            }
        }
    }

    /// Read the configured logins on each visit, including paused and hidden
    /// ones. The usage lineup and the active usage source are independent.
    public func check() async {
        for provider in providers.all where provider.definition.dataSources.contains(where: Self.declaresKeepalive) {
            for account in provider.accounts {
                guard !Task.isCancelled else { return }
                for source in provider.dataSources(for: account) where source.keepsSessionAlive {
                    do {
                        try await source.renewSessionIfDue()
                    } catch is CancellationError {
                        return
                    } catch {
                        AppLog.credentials.debug("\(account.id): scheduled session renewal did not complete")
                    }
                }
            }
        }
    }

    private nonisolated static func declaresKeepalive(_ source: DataSourceDefinition) -> Bool {
        guard case .refreshing(_, .oauth2(let oauth)) = source.credential else { return false }
        return oauth.keepalive
    }
}

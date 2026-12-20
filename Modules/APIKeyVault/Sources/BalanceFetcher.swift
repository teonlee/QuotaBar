import Foundation

/// Asks a provider how much money a key has left. Only DeepSeek and OpenRouter
/// answer; any other provider, an error, a timeout or a non-2xx reply is `nil`.
/// The key and the Authorization header are never logged.
public protocol BalanceFetching: Sendable {
    func balance(for provider: APIKeyProvider, key: String) async -> KeyBalance?
}

public struct BalanceFetcher: BalanceFetching {
    public static let deepSeekURL = URL(string: "https://api.deepseek.com/user/balance")!
    public static let openRouterCreditsURL = URL(string: "https://openrouter.ai/api/v1/credits")!
    public static let openRouterKeyURL = URL(string: "https://openrouter.ai/api/v1/auth/key")!

    private let session: URLSession

    public init(timeout: TimeInterval = 10) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        session = URLSession(configuration: config)
    }

    public func balance(for provider: APIKeyProvider, key: String) async -> KeyBalance? {
        switch provider {
        case .deepseek:
            guard let data = await get(Self.deepSeekURL, key: key) else { return nil }
            return BalanceParser.deepSeek(data)
        case .openrouter:
            if let data = await get(Self.openRouterCreditsURL, key: key),
               let balance = BalanceParser.openRouterCredits(data) {
                return balance
            }
            guard let data = await get(Self.openRouterKeyURL, key: key) else { return nil }
            return BalanceParser.openRouterKey(data)
        default:
            return nil
        }
    }

    private func get(_ url: URL, key: String) async -> Data? {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        return data
    }
}

import Foundation

/// A key's remaining money, as its provider reports it.
public struct KeyBalance: Equatable, Sendable {
    public let amount: Decimal
    /// ISO currency code, uppercased (`USD`, `CNY`).
    public let currency: String

    public init(amount: Decimal, currency: String) {
        self.amount = amount
        self.currency = currency.uppercased()
    }

    public var symbol: String {
        switch currency {
        case "USD": "$"
        case "CNY": "¥"
        default: currency + " "
        }
    }

    /// `$18.40 left`.
    public var pillText: String {
        symbol + Self.format(amount) + " left"
    }

    static func format(_ amount: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.roundingMode = .down
        return formatter.string(from: amount as NSDecimalNumber) ?? "\(amount)"
    }
}

/// Reads the balance endpoints' JSON. Numbers are read as decimals from their
/// text, so `18.4` stays `18.40`, never `18.399999`.
public enum BalanceParser {
    /// DeepSeek `GET /user/balance`:
    /// `{"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"18.40",…}]}`.
    /// A USD entry wins when there are several.
    public static func deepSeek(_ data: Data) -> KeyBalance? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let infos = root["balance_infos"] as? [[String: Any]] else { return nil }
        let balances: [KeyBalance] = infos.compactMap { info in
            guard let currency = info["currency"] as? String,
                  let amount = decimal(info["total_balance"]) else { return nil }
            return KeyBalance(amount: amount, currency: currency)
        }
        return balances.first { $0.currency == "USD" } ?? balances.first
    }

    /// OpenRouter `GET /api/v1/credits`: `{"data":{"total_credits":20,"total_usage":7.5}}`
    /// → total_credits − total_usage, in USD.
    public static func openRouterCredits(_ data: Data) -> KeyBalance? {
        guard let body = dataObject(data),
              let total = decimal(body["total_credits"]),
              let usage = decimal(body["total_usage"]) else { return nil }
        return KeyBalance(amount: max(total - usage, 0), currency: "USD")
    }

    /// OpenRouter `GET /api/v1/auth/key`: `limit_remaining`, else `limit − usage`.
    /// A key with no limit (`"limit": null`) has no balance to show.
    public static func openRouterKey(_ data: Data) -> KeyBalance? {
        guard let body = dataObject(data) else { return nil }
        if let remaining = decimal(body["limit_remaining"]) {
            return KeyBalance(amount: max(remaining, 0), currency: "USD")
        }
        guard let limit = decimal(body["limit"]) else { return nil }
        let usage = decimal(body["usage"]) ?? 0
        return KeyBalance(amount: max(limit - usage, 0), currency: "USD")
    }

    private static func dataObject(_ data: Data) -> [String: Any]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return root["data"] as? [String: Any]
    }

    /// A JSON number or numeric string as a Decimal, read from its text.
    static func decimal(_ value: Any?) -> Decimal? {
        switch value {
        case let string as String:
            return Decimal(string: string.trimmingCharacters(in: .whitespaces), locale: Locale(identifier: "en_US_POSIX"))
        case let number as NSNumber:
            // Not a Bool: JSONSerialization hands those back as NSNumber too.
            guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
            return Decimal(string: number.stringValue, locale: Locale(identifier: "en_US_POSIX"))
        default:
            return nil
        }
    }
}

import DataSources
import Foundation

/// Local (Teon) addition: AWSClients without the AWS SDK, for `AYBAR_NO_AWS=1 swift build`
/// (Package.swift). Same API as Sources/AWSClients.swift; Amazon Bedrock just reports
/// that this build can't read CloudWatch, and prices nothing.
public enum AWSClients {
    public static func makeCloudWatch() -> any CloudWatchClient {
        UnavailableCloudWatchClient()
    }

    public static func makePriceCatalog() -> any PriceCatalog {
        EmptyPriceCatalog()
    }
}

struct UnavailableCloudWatchClient: CloudWatchClient {
    struct Unavailable: LocalizedError {
        var errorDescription: String? { "This QuotaBar build was made without the AWS SDK; Amazon Bedrock is unavailable" }
    }

    func sums(namespace: String, dimension: String, metrics: [String], region: String, profile: String?,
              from: Date, to: Date) async throws -> [String: [String: Double]] {
        throw Unavailable()
    }
}

struct EmptyPriceCatalog: PriceCatalog {
    func prices(service: String, ids: [String]) async -> [String: [String: String]] { [:] }
}

import Foundation

/// Where the vault keeps its rows' non-secret metadata.
public protocol APIKeyMetadataStoring: Sendable {
    func load() -> [APIKeyMetadata]
    func save(_ items: [APIKeyMetadata]) throws
}

/// `~/.aybar/api-keys-metadata.json`, mode 0600. Holds no secret: the key itself
/// is never a field of `APIKeyMetadata`.
public struct FileAPIKeyMetadataStore: APIKeyMetadataStoring {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".aybar", isDirectory: true)
            .appendingPathComponent("api-keys-metadata.json")
    }

    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public func load() -> [APIKeyMetadata] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? Self.decoder().decode([APIKeyMetadata].self, from: data)) ?? []
    }

    public func save(_ items: [APIKeyMetadata]) throws {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        let data = try Self.encoder().encode(items)
        try data.write(to: fileURL, options: [.atomic])
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}

/// Metadata kept in memory — tests and previews.
public final class InMemoryAPIKeyMetadataStore: APIKeyMetadataStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [APIKeyMetadata]

    public init(_ items: [APIKeyMetadata] = []) {
        self.items = items
    }

    public func load() -> [APIKeyMetadata] {
        lock.withLock { items }
    }

    public func save(_ items: [APIKeyMetadata]) throws {
        lock.withLock { self.items = items }
    }
}

import Foundation

/// Everything the vault knows about a key except the key itself. This is what
/// lands in `~/.aybar/api-keys-metadata.json`; the secret lives only in the
/// Keychain, under `id`.
public struct APIKeyMetadata: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var providerName: String
    public var providerType: APIKeyProvider
    public var colorHex: String
    public var note: String
    public var maskedTail: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        providerName: String,
        providerType: APIKeyProvider,
        colorHex: String? = nil,
        note: String,
        maskedTail: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.providerName = providerName
        self.providerType = providerType
        self.colorHex = colorHex ?? providerType.colorHex
        self.note = note
        self.maskedTail = maskedTail
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// The masked form of a key a row shows: a short, well-known prefix, four dots,
/// and the last four characters — `sk-••••a8f2`, `sk-or-••••91bc`, `AIza••••Qk3s`.
public enum KeyMask {
    public static let dots = "••••"

    /// Prefixes recognised in keys that have no hyphen.
    static let bareprefixes = ["AIza", "snx"]

    /// Keys shorter than this show only the dots: a prefix and a tail would
    /// give away too much of them.
    static let minimumLengthForTail = 12

    public static func maskedTail(for rawKey: String) -> String {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key.count >= minimumLengthForTail else { return dots }
        let prefix = prefix(of: key)
        // A prefix may be at most half the key, and at least eight characters
        // must follow it, so some stay hidden besides the four shown.
        guard prefix.count <= key.count / 2, key.count - prefix.count >= 8 else { return dots }
        return prefix + dots + String(key.suffix(4))
    }

    /// Up to two short, all-letter segments before a hyphen (`sk-`, `sk-or-`,
    /// `sk-ant-`), or a known bare prefix (`AIza`). Anything else: no prefix.
    static func prefix(of key: String) -> String {
        if key.contains("-") {
            var segments: [Substring] = []
            for segment in key.split(separator: "-", omittingEmptySubsequences: false).dropLast() {
                guard segments.count < 2,
                      (1...4).contains(segment.count),
                      segment.allSatisfy({ $0.isASCII && $0.isLetter }) else { break }
                segments.append(segment)
            }
            return segments.isEmpty ? "" : segments.joined(separator: "-") + "-"
        }
        return bareprefixes.first { key.hasPrefix($0) } ?? ""
    }
}

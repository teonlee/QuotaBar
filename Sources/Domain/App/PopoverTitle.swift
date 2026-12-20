import Foundation

/// The name at the top of the popover: *QuotaBar* until the person names it
/// their own way (Settings → Appearance → Popover Title).
///
/// What they typed is kept as typed; the rule applies when it is shown, so a
/// later rule never rewrites their settings file.
public struct PopoverTitle: Sendable, Equatable {
    public static let productName = "QuotaBar"
    public static let maxLength = 24

    /// The product's name before the rename. Stored as a title, it counts as
    /// never named.
    private static let formerProductName = "AyBar"

    /// The text as the person typed it, `""` when never set.
    public let typed: String

    public init(_ typed: String) {
        self.typed = typed
    }

    /// One line, at most `maxLength` characters, no whitespace around it;
    /// *QuotaBar* when nothing is left.
    public var shown: String {
        guard !isDefault else { return Self.productName }
        let oneLine = typed
            .components(separatedBy: .newlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let name = String(oneLine.trimmingCharacters(in: .whitespaces).prefix(Self.maxLength))
            .trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? Self.productName : name
    }

    /// True while the person hasn't named it: nothing typed but whitespace,
    /// or exactly the product's former name.
    public var isDefault: Bool {
        typed == Self.formerProductName || typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

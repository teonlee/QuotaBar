import Foundation

/// The provider presets the API Keys vault offers. Only DeepSeek and OpenRouter
/// can report a balance; every other preset shows no balance pill.
public enum APIKeyProvider: String, Codable, CaseIterable, Identifiable, Sendable {
    case deepseek
    case openrouter
    case soniox
    case claude
    case gemini
    case openai
    case custom

    public var id: String { rawValue }

    /// The name a row shows; Custom rows carry their own name.
    public var displayName: String {
        switch self {
        case .deepseek: "DeepSeek"
        case .openrouter: "OpenRouter"
        case .soniox: "Soniox"
        case .claude: "Claude API"
        case .gemini: "Gemini"
        case .openai: "OpenAI"
        case .custom: "Custom"
        }
    }

    /// The row's dot colour, as `#RRGGBB`.
    public var colorHex: String {
        switch self {
        case .deepseek: "#4D6BFE"
        case .openrouter: "#6467F2"
        case .soniox: "#14B8A6"
        case .claude: "#D97757"
        case .gemini: "#4285F4"
        case .openai: "#10A37F"
        case .custom: "#8E8E93"
        }
    }

    /// Whether this provider exposes a balance endpoint the vault reads.
    public var supportsBalance: Bool {
        self == .deepseek || self == .openrouter
    }
}

import Foundation
import Providers
import Quotas

/// The words of the Accounts card, read from the provider's definition —
/// one card for every provider that can have accounts.
@MainActor
struct AccountsCardText {
    /// One way *Add Account* offers, as its row says it.
    struct Way: Equatable {
        let way: AddAccountWay
        /// *Sign in with Google (Subscription)*
        let label: String
        /// What it does, under the label.
        let summary: String?
        /// *Sign In…*, *Choose…*, *Use*, *Enter…*
        let button: String
        /// The row's SF Symbol.
        let symbol: String
        /// The subscription's own way, offered first.
        let isRecommended: Bool
        /// The form behind the subscription ways — folded under *Advanced*.
        let isAdvanced: Bool
    }

    let provider: Provider

    private var accounts: ProviderDefinition.Accounts? { provider.definition.accounts }
    private var name: String { provider.name }

    var count: String {
        provider.accounts.count == 1 ? "1 account" : "\(provider.accounts.count) accounts"
    }

    var defaultLoginDescription: String {
        if let thisMac = accounts?.thisMac, provider.definition.cli == nil { return "This Mac's \(thisMac.app) login" }
        return provider.definition.cli == nil ? "Default account" : "Your \(provider.name) CLI's own login"
    }

    // MARK: - The sheet's header

    /// *Add Antigravity Account (Google AI Pro)*
    var sheetTitle: String {
        accounts?.plan.map { "Add \(name) Account (\($0))" } ?? "Add \(name) Account"
    }

    /// *Reads your Google AI Pro / Ultra quota through Antigravity (agy)*
    var sheetSubtitle: String? { accounts?.summary }

    /// Where the subscription is read instead — Gemini's banner.
    var handOff: ProviderDefinition.Accounts.HandOff? { accounts?.handOff }

    // MARK: - The ways

    /// *Add Account*'s choices — what the definition says, easiest first.
    var ways: [Way] {
        let all = accounts?.ways ?? []
        let hasSubscriptionWay = all.contains { $0 != .form }
        return all.enumerated().map { index, way in
            switch way {
            case .signIn:
                return Way(way: way, label: signInTitle + " (Subscription)", summary: signInSummary, button: "Sign In…",
                           symbol: signsInInTerminal ? "terminal" : "globe", isRecommended: index == 0, isAdvanced: false)
            case .folder:
                return Way(way: way, label: "Choose Signed-in Folder…",
                           summary: accounts?.folder?.summary ?? "A folder you already signed in to \(name) in — native folder picker",
                           button: "Choose…", symbol: "folder.fill", isRecommended: false, isAdvanced: false)
            case .thisMac:
                return Way(way: way, label: thisMacTitle, summary: thisMacSummary, button: "Use",
                           symbol: accounts?.subscription == .session ? "safari" : "desktopcomputer",
                           isRecommended: index == 0, isAdvanced: false)
            case .form:
                return Way(way: way, label: formTitle, summary: accounts?.advanced?.note, button: "Enter…",
                           symbol: asksForSecret ? "key.fill" : "gearshape", isRecommended: false,
                           isAdvanced: hasSubscriptionWay)
            }
        }
    }

    /// What the sign-in way is called, without *(Subscription)*.
    var signInTitle: String {
        if let title = accounts?.signIn?.title { return title }
        switch accounts?.subscription {
        case .cli?: return "Sign in with \(name) CLI"
        default: return "Sign in with Browser"
        }
    }

    private var signInSummary: String {
        if let summary = accounts?.signIn?.summary { return summary }
        return signsInInTerminal
            ? "Runs \(name)'s own login in Terminal, in a new folder of its own"
            : "Opens your browser to sign in, in a new folder of its own"
    }

    private var thisMacTitle: String {
        let app = accounts?.thisMac?.app ?? name
        return accounts?.subscription == .session ? "Use this Mac's \(app) session" : "Use this Mac's \(app) login"
    }

    private var thisMacSummary: String {
        let app = accounts?.thisMac?.app ?? name
        return "Finds the login \(app) keeps on this Mac — nothing to type or paste"
    }

    /// The form's way: the definition's title for it, else the key it asks for.
    private var formTitle: String {
        if let title = accounts?.advanced?.title { return title }
        let label = fields.first?.label ?? "Details"
        return asksForSecret ? "Enter \(label)" : label
    }

    /// Whether the definition's sign-in runs in Terminal.
    var signsInInTerminal: Bool { provider.accounts.signsInInTerminal }

    /// What *Add Account*'s form asks for.
    var fields: [Setting] { provider.accounts.form }

    /// Whether the form keeps a secret — the only time the Keychain is named.
    var asksForSecret: Bool { fields.contains { $0.kind == .secret } }

    /// Under the form: where its values go. The Keychain only for a secret.
    var formHint: String {
        asksForSecret ? "Kept for this account only. Keys are saved in your Keychain." : "Kept for this account only."
    }

    /// The note under the ways of a subscription — how the account shows and
    /// where its login stays.
    var subscriptionNote: String? {
        guard accounts?.subscription != nil, accounts?.ways.contains(where: { $0 != .form }) == true else { return nil }
        let plan = accounts?.plan.map { ", with a \($0) plan label" } ?? ""
        return "Shown by its email address when the login names one\(plan). The login stays in \(name)'s own saved login; signing in needs no API key."
    }

    // MARK: - The account it added

    /// *Antigravity · Subscription · via Sign in with Google*
    func addedLine(for account: Account) -> String {
        let via: String
        switch account.madeBy {
        case .signIn?: via = "via " + signInTitle
        case .folder?: via = "via Signed-in Folder"
        case .form?, nil:
            if account.isDefault, let app = accounts?.thisMac?.app { via = "via this Mac's \(app) login" }
            else { via = asksForSecret ? "via API key" : "via \(formTitle)" }
        }
        let kind = account.madeBy == .form && asksForSecret ? nil : (accounts?.subscription == nil ? nil : "Subscription")
        return ([name, kind, via].compactMap { $0 }).joined(separator: " · ")
    }

    /// The plan badge: the plan its usage named, else the one the sign-in reads.
    func planBadge(for account: Account) -> String? {
        if let tier = account.snapshot?.accountTier { return tier.badgeText.uppercased() }
        guard account.madeBy != .form || !asksForSecret else { return nil }
        return accounts?.plan?.uppercased()
    }

    // MARK: - The card

    /// The login a person runs themselves to sign in to `folder`.
    func signInCommand(in folder: String) -> String? {
        guard let call = try? provider.definition.signInCall(into: folder) else { return nil }
        let variables = call.environment.set.sorted { $0.key < $1.key }.map { "\($0.key)=\(Self.shellQuoted($0.value))" }
        return (variables + [call.cli] + call.args.map(Self.shellQuoted)).joined(separator: " ")
    }

    func removeMessage(for account: Account) -> String {
        if account.madeBy == .form, signedInFolder(of: account) == nil {
            return "Removes \(account.displayName) from QuotaBar and deletes its saved keys."
        }
        if account.folder?.goesWithAccount == true {
            return "Removes \(account.displayName) from QuotaBar and deletes the sign-in QuotaBar kept for it."
        }
        return "Removes \(account.displayName) from QuotaBar. Its login and folder stay where they are."
    }

    /// Whether the last refresh says the login needs signing in again.
    func needsReauth(_ account: Account) -> Bool {
        guard let tag = (account.lastError as? UsageError)?.tag else { return false }
        return tag == "sessionExpired" || tag == "authenticationRequired"
    }

    /// `nil` when the card can sign in again itself — a folder AyBar
    /// made; otherwise how the person does it in their own folder.
    func reauthHelp(for account: Account) -> String? {
        if account.madeBy == .form {
            if let folder = signedInFolder(of: account) {
                return "Sign in again in \(folder) with your CLI, then refresh."
            }
            return "Remove this account and add it again with a valid key."
        }
        if account.isDefault, provider.definition.cli == nil {
            // The key lookup says how its key comes back — Cursor: the app's own login.
            return provider.configuration.keyHint ?? "Update the default account's key in Settings, then refresh."
        }
        guard let folder = account.folder else { return nil }
        // A login that asks questions in the terminal is signed in again there.
        guard !folder.goesWithAccount || signsInInTerminal else { return nil }
        guard let command = signInCommand(in: folder.url.path) else { return "Sign in again in \(folder.url.path), then refresh." }
        return "Sign in again yourself: \(command) — then refresh."
    }

    /// As a shell needs it to arrive unchanged — so a pasted command works.
    private static func shellQuoted(_ argument: String) -> String {
        let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_./=:@~"))
        guard argument.unicodeScalars.contains(where: { !plain.contains($0) }) else { return argument }
        return "'" + argument.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    /// The folder an account made by the form signed in at — its path setting.
    private func signedInFolder(of account: Account) -> String? {
        fields.lazy.compactMap { $0.path(in: account.values) }.first
    }
}

/// The overview's groups: every subscription provider, by how it signs in.
@MainActor
enum SubscriptionGroupText {
    static let title = "Unified Subscription Support Across All 20 Subscription Providers"
    static let subtitle = "Every subscription provider gets “Sign in” — no API key needed"

    static func name(of group: ProviderDefinition.Accounts.Subscription) -> String {
        switch group {
        case .browser: "Browser OAuth (Google / provider login)"
        case .cli: "CLI Sign-in"
        case .app: "Local App / IDE login"
        case .session: "Folder Picker / Browser Session"
        }
    }

    /// The products in each group, in the overview's order — groups with none left out.
    static func groups(of providers: [Provider]) -> [(group: ProviderDefinition.Accounts.Subscription, providers: [Provider])] {
        ProviderDefinition.Accounts.Subscription.allCases.compactMap { group in
            let members = providers.filter { $0.definition.accounts?.subscription == group }
            return members.isEmpty ? nil : (group, members)
        }
    }
}

import SwiftUI
import AppKit
import Domain
import Providers

/// *Add Account*: how (the definition's ways, the subscription's own first)
/// → verify (who it is, then a first fetch) → an optional name. Nothing is
/// added until AyBar knows who the login is; *Add anyway* exists only after
/// that. A hand-off banner sends the person to the provider that reads the
/// subscription instead (Gemini → Antigravity).
struct AddAccountSheet: View {
    let provider: Provider
    let monitor: QuotaMonitor
    /// Opens *Add Account* for another provider — the banner's button.
    var onHandOff: ((String) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme

    private enum Step {
        case how
        case form
        case signingIn(Task<Void, Never>, checkingFolder: Bool)
        case inTerminal(folder: URL, script: URL)
        case verify(Account, fetch: FetchCheck)
        case name(Account)
        case failed(String)
    }

    private enum FetchCheck {
        case running
        case passed
        case failed(String)
    }

    @State private var step: Step = .how
    @State private var name = ""
    @State private var entered: [String: String] = [:]
    @State private var terminalError: String?
    /// The link in the error the Terminal login printed, if any.
    @State private var verificationLink: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsAdvanced = false

    private var text: AccountsCardText { AccountsCardText(provider: provider) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if case .how = step, let handOff = text.handOff, onHandOff != nil {
                handOffBanner(handOff)
            }
            content
        }
        .padding(24)
        .frame(width: 540)
        .onAppear {
            if text.ways.count == 1, let only = text.ways.first, only.way == .form { start(only.way) }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            ProviderIconView(providerId: provider.id, size: 36, showGlow: false)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(text.sheetTitle).font(.title3.bold()).foregroundStyle(theme.textPrimary)
                if let subtitle = text.sheetSubtitle {
                    Text(subtitle).font(theme.font(size: 12)).foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Button { cancel() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(theme.textSecondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(theme.glassBackground))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }

    private func handOffBanner(_ handOff: ProviderDefinition.Accounts.HandOff) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(theme.statusWarning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(handOff.title).font(theme.font(size: 13, weight: .semibold)).foregroundStyle(theme.statusWarning)
                if let line = handOff.text {
                    Text(line).font(theme.font(size: 11)).foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Button {
                dismiss()
                onHandOff?(handOff.provider)
            } label: {
                Text("\(handOff.button) →")
                    .font(theme.font(size: 12, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.yellow))
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(theme.statusWarning.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.statusWarning.opacity(0.45), lineWidth: 1))
    }

    // MARK: - Steps

    @ViewBuilder
    private var content: some View {
        switch step {
        case .how:
            caption("Choose how to add this account")
            ForEach(text.ways.filter { !$0.isAdvanced }, id: \.label) { way in
                WayRow(way: way) { start(way.way) }
            }
            if let advanced = text.ways.first(where: \.isAdvanced) {
                advancedSection(advanced)
            }
            if let note = text.subscriptionNote {
                Label {
                    Text(note).font(theme.font(size: 11)).foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "info.circle").foregroundStyle(theme.textSecondary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(theme.glassBackground))
            }
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }

        case .form:
            formFields
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add") { addFromForm() }.keyboardShortcut(.defaultAction)
            }

        case .signingIn(let task, let checkingFolder):
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(checkingFolder ? "Checking the signed-in folder…" : "Finish signing in in your browser…").foregroundStyle(theme.textPrimary)
            }
            if !checkingFolder {
                Text("QuotaBar made a new folder for this login. Your usual \(provider.name) login isn't touched.")
                    .font(.callout).foregroundStyle(theme.textSecondary)
            }
            HStack { Spacer(); Button("Cancel") { task.cancel(); step = .how }.keyboardShortcut(.cancelAction) }

        case .inTerminal(let folder, let script):
            HStack(spacing: 10) {
                Image(systemName: "terminal").foregroundStyle(theme.accentPrimary)
                Text("Finish signing in in Terminal…").foregroundStyle(theme.textPrimary)
            }
            Text("QuotaBar opened \(provider.name)'s own login in Terminal, in a new folder of its own. Your usual \(provider.name) login isn't touched. When Terminal says it's done, come back here.")
                .font(.callout).foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let terminalError {
                Text(terminalError).foregroundStyle(theme.statusWarning)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            if let verificationLink {
                Button("Open Verification Link") { NSWorkspace.shared.open(verificationLink) }
                    .help(verificationLink.absoluteString)
            }
            HStack {
                Button("Cancel") { provider.accounts.cancelSignIn(in: folder); step = .how }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Open Terminal Again") {
                    terminalError = NSWorkspace.shared.open(script) ? nil : "Couldn’t open Terminal. Try again."
                    verificationLink = nil
                }
                Button("I've Signed In") { finishTerminalSignIn(in: folder) }.keyboardShortcut(.defaultAction)
            }

        case .verify(let account, let fetch):
            if account.madeBy == .form {
                check(true, "Saved for this account")
            } else {
                check(true, "Found a login")
                if let email = account.accountEmail { check(true, "Signed in as \(email)") }
            }
            switch fetch {
            case .running:
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Fetching usage…") }
            case .passed:
                check(true, "Fetched usage")
            case .failed(let reason):
                check(false, reason)
            }
            caption("Preview of added account")
            AddedAccountPreview(account: account, text: text)
            HStack {
                if case .failed = fetch {
                    if !account.isDefault {
                        Button("Remove") {
                            AppSettings.shared.forgetMenuBarLogin(account)
                            provider.accounts.remove(account)
                            dismiss()
                        }
                    }
                    Spacer()
                    Button("Retry") { verify(account) }
                    // Only a login AyBar knows the owner of may stay unchecked.
                    if account.madeBy != .form, !account.isDefault, account.accountEmail != nil {
                        Button("Add anyway") { name = account.accountEmail ?? ""; step = .name(account) }
                    }
                } else {
                    Spacer()
                    Button(account.isDefault ? "Done" : "Next") {
                        if account.isDefault { dismiss() } else { name = account.accountEmail ?? ""; step = .name(account) }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled({ if case .running = fetch { return true }; return false }())
                }
            }

        case .name(let account):
            Text("Name (optional)").font(.callout).foregroundStyle(theme.textSecondary)
            TextField(account.accountEmail ?? "Name", text: $name).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Done") {
                    provider.accounts.rename(account, to: name == account.accountEmail ? "" : name)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }

        case .failed(let message):
            check(false, message)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Try Again") { step = .how }.keyboardShortcut(.defaultAction)
            }
        }
    }

    /// The form behind the subscription ways, folded until asked for.
    private func advancedSection(_ way: AccountsCardText.Way) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { showsAdvanced.toggle() }
            } label: {
                HStack(spacing: 12) {
                    WayIcon(symbol: way.symbol)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Advanced / \(way.label)").font(theme.font(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                        if let summary = way.summary {
                            Text(summary).font(theme.font(size: 11)).foregroundStyle(theme.textSecondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(theme.textTertiary)
                        .rotationEffect(.degrees(showsAdvanced ? 90 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(showsAdvanced ? "Collapses the form" : "Shows the form")
            if showsAdvanced {
                formFields
                HStack { Spacer(); Button("Add") { addFromForm() } }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(theme.glassBackground))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.glassBorder, lineWidth: theme.cardBorderWidth))
    }

    @ViewBuilder
    private var formFields: some View {
        ForEach(text.fields) { setting in
            SettingField(setting: setting, value: Binding(
                get: { setting.value(from: entered[setting.id]) },
                set: { entered[setting.id] = $0 }
            ))
        }
        Text(text.formHint).font(.caption).foregroundStyle(theme.textSecondary)
    }

    private func caption(_ title: String) -> some View {
        Text(title.uppercased())
            .font(theme.font(size: 10, weight: .semibold))
            .tracking(1.0)
            .foregroundStyle(theme.textTertiary)
            .accessibilityAddTraits(.isHeader)
    }

    private func check(_ passed: Bool, _ line: String) -> some View {
        Label {
            Text(line).foregroundStyle(theme.textPrimary).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: passed ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(passed ? theme.statusHealthy : theme.statusCritical)
        }
    }

    // MARK: - Doing it

    private func cancel() {
        switch step {
        case .signingIn(let task, _): task.cancel()
        case .inTerminal(let folder, _): provider.accounts.cancelSignIn(in: folder)
        default: break
        }
        dismiss()
    }

    private func start(_ way: AddAccountWay) {
        switch way {
        case .signIn where provider.accounts.signsInInTerminal:
            do {
                let prepared = try provider.accounts.prepareTerminalSignIn()
                terminalError = NSWorkspace.shared.open(prepared.script) ? nil : "Couldn’t open Terminal. Try again."

                step = .inTerminal(folder: prepared.folder, script: prepared.script)
            } catch {
                step = .failed(error.localizedDescription)
            }
        case .signIn:
            let task = Task { @MainActor in
                do {
                    let account = try await provider.accounts.signIn()
                    verify(account)
                } catch is CancellationError {
                    step = .how
                } catch {
                    if !Task.isCancelled { step = .failed(error.localizedDescription) }
                }
            }
            step = .signingIn(task, checkingFolder: false)
        case .folder:
            chooseFolder()
        case .thisMac:
            do {
                verify(try provider.accounts.useThisMac())
            } catch {
                step = .failed(error.localizedDescription)
            }
        case .form:
            step = .form
        }
    }

    private func finishTerminalSignIn(in folder: URL) {
        Task { @MainActor in
            do {
                verify(try await provider.accounts.finishSignIn(in: folder))
            } catch {
                // Kept: the person may still be signing in. Cancel takes the folder.
                terminalError = error.localizedDescription + " Finish in Terminal, then try again."
                verificationLink = (error as? TerminalSignInNotFinished)?.link
            }
        }
    }

    private func addFromForm() {
        do {
            verify(try provider.accounts.add(filling: entered))
        } catch {
            step = .failed(error.localizedDescription)
        }
    }

    private func chooseFolder() {
        FolderPicker.choose(message: "Choose the folder this \(provider.name) login lives in.", prompt: "Add Account") { url in
            let task = Task { @MainActor in
                do {
                    verify(try await provider.accounts.importLogin(at: url))
                } catch {
                    if !Task.isCancelled { step = .failed(error.localizedDescription) }
                }
            }
            step = .signingIn(task, checkingFolder: true)
        }
    }

    private func verify(_ account: Account) {
        step = .verify(account, fetch: .running)
        Task { @MainActor in
            do {
                try await provider.refresh(account)
                step = .verify(account, fetch: .passed)
            } catch {
                step = .verify(account, fetch: .failed(error.localizedDescription))
            }
        }
    }
}

/// One way to add an account: its icon, what it is, and its button.
private struct WayRow: View {
    let way: AccountsCardText.Way
    let action: () -> Void
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            WayIcon(symbol: way.symbol)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(way.label).font(theme.font(size: 13, weight: .semibold)).foregroundStyle(theme.textPrimary)
                    if way.isRecommended {
                        Text("RECOMMENDED")
                            .font(theme.font(size: 9, weight: .bold))
                            .foregroundStyle(theme.statusHealthy)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(theme.statusHealthy.opacity(0.15)))
                    }
                }
                if let summary = way.summary {
                    Text(summary).font(theme.font(size: 11)).foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if way.isRecommended {
                Button(way.button, action: action).buttonStyle(.borderedProminent)
            } else {
                Button(way.button, action: action).buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(way.isRecommended ? theme.accentPrimary.opacity(0.08) : theme.glassBackground))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .stroke(way.isRecommended ? theme.accentPrimary.opacity(0.7) : theme.glassBorder, lineWidth: way.isRecommended ? 1.5 : theme.cardBorderWidth))
        .accessibilityElement(children: .combine)
    }
}

private struct WayIcon: View {
    let symbol: String
    @Environment(\.appTheme) private var theme

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(symbol == "folder.fill" ? Color.blue : theme.textPrimary)
            .frame(width: 34, height: 34)
            .background(RoundedRectangle(cornerRadius: 8).fill(theme.glassBackground))
            .accessibilityHidden(true)
    }
}

/// The account as it will be listed: avatar, email, plan badge, how it was added.
private struct AddedAccountPreview: View {
    let account: Account
    let text: AccountsCardText
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            Text(String(account.displayName.prefix(1)).uppercased())
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.purple))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(account.accountEmail ?? account.displayName)
                        .font(theme.font(size: 13, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let badge = text.planBadge(for: account) {
                        Text(badge)
                            .font(theme.font(size: 9, weight: .bold))
                            .foregroundStyle(Color.purple)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.purple.opacity(0.18)))
                    }
                }
                Text(text.addedLine(for: account)).font(theme.font(size: 11)).foregroundStyle(theme.textSecondary)
            }
            Spacer(minLength: 8)
            if let left = account.percentLeft {
                ProgressView(value: left, total: 100)
                    .progressViewStyle(.linear)
                    .tint(theme.statusHealthy)
                    .frame(width: 90)
                    .accessibilityLabel("\(Int(left))% left")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(theme.glassBackground))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.glassBorder, lineWidth: theme.cardBorderWidth))
    }
}

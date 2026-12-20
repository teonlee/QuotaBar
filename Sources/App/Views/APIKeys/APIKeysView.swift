import APIKeyVault
import AppKit
import SwiftUI

/// fork: the app-lifetime vault. Its clipboard timer must outlive the popover.
@MainActor
enum APIKeyVaultHost {
    static let shared: APIKeyVault = {
        let vault = APIKeyVault(
            metadataStore: FileAPIKeyMetadataStore(fileURL: FileAPIKeyMetadataStore.defaultURL),
            secretStore: KeychainSecretStore(),
            fetcher: BalanceFetcher(timeout: 10),
            unlocker: DeviceOwnerUnlocker(),
            clipboard: ClipboardAutoClear(pasteboard: SystemSecretPasteboard())
        )
        // An LSUIElement app must be active for the Touch ID prompt to show.
        vault.beforeUnlock = { NSApp.activate() }
        return vault
    }()
}

/// fork: what the Add / Edit card is editing. The key text lives here only
/// while the card is open; Save or Cancel drops it.
struct APIKeyDraft: Equatable {
    var editingId: UUID?
    var provider: APIKeyProvider = .deepseek
    var customName = ""
    var key = ""
    var note = ""

    var isEditing: Bool { editingId != nil }

    static func editing(_ item: APIKeyMetadata) -> APIKeyDraft {
        APIKeyDraft(
            editingId: item.id,
            provider: item.providerType,
            customName: item.providerType == .custom ? item.providerName : "",
            key: "",
            note: item.note
        )
    }
}

/// fork: the API Keys view — the rows, the copy banner, and Add Key.
struct APIKeysView: View {
    let vault: APIKeyVault
    @Binding var draft: APIKeyDraft?
    var maxListHeight: CGFloat

    @Environment(\.appTheme) private var theme
    @State private var pendingDeleteId: UUID?
    @State private var isHoveringRefresh = false

    private var hasBalanceRows: Bool {
        vault.items.contains { $0.providerType.supportsBalance }
    }

    var body: some View {
        VStack(spacing: 10) {
            if let current = draft {
                APIKeyEditorCard(
                    draft: Binding(get: { draft ?? current }, set: { draft = $0 }),
                    onCancel: { withAnimation(.easeInOut(duration: 0.18)) { draft = nil } },
                    onSave: save
                )
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                list
                    .transition(.opacity)
            }
        }
        .task { await vault.refreshBalances() }
    }

    // MARK: - List

    private var list: some View {
        VStack(spacing: 10) {
            HStack {
                Text(vault.items.isEmpty ? "No keys yet" : "\(vault.items.count) key\(vault.items.count == 1 ? "" : "s")")
                    .popoverFont(10.5, weight: .medium)
                    .foregroundStyle(theme.textTertiary)
                Spacer()
                if hasBalanceRows {
                    refreshButton
                }
            }

            if vault.items.isEmpty {
                emptyState
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(vault.items) { item in
                            APIKeyRowView(
                                item: item,
                                balance: vault.balances[item.id],
                                isConfirmingDelete: pendingDeleteId == item.id,
                                onCopy: { copy(item) },
                                onEdit: { withAnimation(.easeInOut(duration: 0.18)) { draft = .editing(item) } },
                                onAskDelete: { withAnimation(.easeInOut(duration: 0.15)) { pendingDeleteId = item.id } },
                                onCancelDelete: { withAnimation(.easeInOut(duration: 0.15)) { pendingDeleteId = nil } },
                                onConfirmDelete: { delete(item) }
                            )
                        }
                    }
                    .padding(.vertical, 1)
                }
                .frame(maxHeight: maxListHeight)
            }

            if let seconds = vault.clipboard.secondsRemaining {
                copiedBanner(seconds)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else if let error = vault.lastError {
                Text(error)
                    .popoverFont(10.5, weight: .medium)
                    .foregroundStyle(theme.statusWarning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            }

            Button {
                vault.lastError = nil
                withAnimation(.easeInOut(duration: 0.18)) { draft = APIKeyDraft() }
            } label: {
                Label("Add Key", systemImage: "plus")
                    .popoverFont(12.5, weight: .semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundStyle(.white)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlAccentColor)))
                    .contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
        }
        .animation(.easeInOut(duration: 0.2), value: vault.clipboard.secondsRemaining == nil)
    }

    private var refreshButton: some View {
        Button {
            Task { await vault.refreshBalances(force: true) }
        } label: {
            Image(systemName: "arrow.clockwise")
                .popoverFont(10.5, weight: .semibold)
                .foregroundStyle(isHoveringRefresh ? theme.textSecondary : theme.textTertiary)
                .rotationEffect(.degrees(vault.isRefreshingBalances ? 360 : 0))
                .animation(vault.isRefreshingBalances ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default,
                           value: vault.isRefreshingBalances)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(vault.isRefreshingBalances)
        .onHover { isHoveringRefresh = $0 }
        .help("Refresh balances")
        .accessibilityLabel("Refresh balances")
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "key.horizontal")
                .popoverFont(20, weight: .regular)
                .foregroundStyle(theme.textTertiary)
            Text("Keep API keys encrypted in your Keychain.\nCopy them with Touch ID.")
                .popoverFont(11, weight: .medium)
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(theme.cardGradient)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.glassBorder, lineWidth: theme.isOutlined ? theme.cardBorderWidth : 0.5))
        )
    }

    private func copiedBanner(_ seconds: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill")
                .popoverFont(10, weight: .semibold)
            Text("Copied with Touch ID · Clipboard clears in \(seconds)s.")
                .popoverFont(11, weight: .medium)
                .monospacedDigit()
            Spacer(minLength: 0)
        }
        .foregroundStyle(theme.statusHealthy)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9).fill(theme.statusHealthy.opacity(0.12)))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Actions

    private func copy(_ item: APIKeyMetadata) {
        vault.lastError = nil
        Task {
            switch await vault.copy(id: item.id) {
            case .copied: break
            case .notUnlocked: vault.lastError = "Not copied — Touch ID or password was cancelled or unavailable."
            case .missingSecret: vault.lastError = "Not copied — this key is missing from the Keychain."
            }
        }
    }

    private func delete(_ item: APIKeyMetadata) {
        pendingDeleteId = nil
        do {
            try vault.delete(id: item.id)
        } catch {
            vault.lastError = "Couldn't delete \(item.providerName)'s key."
        }
    }

    private func save(_ current: APIKeyDraft) {
        do {
            if let id = current.editingId {
                try vault.update(id: id, provider: current.provider, customName: current.customName, key: current.key, note: current.note)
            } else {
                try vault.add(provider: current.provider, customName: current.customName, key: current.key, note: current.note)
            }
            withAnimation(.easeInOut(duration: 0.18)) { draft = nil }
            Task { await vault.refreshBalances() }
        } catch APIKeyVault.VaultError.emptyName {
            vault.lastError = "Enter a name for the custom provider."
        } catch APIKeyVault.VaultError.emptyKey {
            vault.lastError = "Paste the API key."
        } catch {
            vault.lastError = "Couldn't save to the Keychain."
        }
    }
}

/// fork: one key — dot, provider, purpose, masked tail, balance pill, copy.
struct APIKeyRowView: View {
    let item: APIKeyMetadata
    let balance: KeyBalance?
    let isConfirmingDelete: Bool
    let onCopy: () -> Void
    let onEdit: () -> Void
    let onAskDelete: () -> Void
    let onCancelDelete: () -> Void
    let onConfirmDelete: () -> Void

    @Environment(\.appTheme) private var theme
    @State private var isHovering = false

    private var dotColor: Color {
        Color(hex: item.colorHex) ?? theme.textTertiary
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.providerName)
                        .popoverFont(12.5, weight: .bold)
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                    if !item.note.isEmpty {
                        Text(item.note)
                            .popoverFont(10.5, weight: .regular)
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                    }
                    Text(item.maskedTail)
                        .popoverFont(10, weight: .regular, design: .monospaced)
                        .foregroundStyle(theme.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if isHovering && !isConfirmingDelete {
                    HStack(spacing: 2) {
                        iconButton("pencil", help: "Edit", action: onEdit)
                        iconButton("trash", help: "Delete", action: onAskDelete)
                    }
                    .transition(.opacity)
                }

                if item.providerType.supportsBalance, let balance {
                    Text(balance.pillText)
                        .popoverFont(10.5, weight: .semibold)
                        .monospacedDigit()
                        .foregroundStyle(theme.statusHealthy)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(theme.statusHealthy.opacity(0.13)))
                        .lineLimit(1)
                        .fixedSize()
                }

                Button(action: onCopy) {
                    Image(systemName: "doc.on.doc")
                        .popoverFont(12, weight: .medium)
                        .foregroundStyle(theme.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(RoundedRectangle(cornerRadius: 7).fill(theme.glassBackground))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Copy with Touch ID")
                .accessibilityLabel("Copy \(item.providerName) key")
            }

            if isConfirmingDelete {
                HStack(spacing: 8) {
                    Text("Delete this key from the Keychain?")
                        .popoverFont(10.5, weight: .medium)
                        .foregroundStyle(theme.textSecondary)
                    Spacer()
                    Button("Cancel", action: onCancelDelete)
                        .buttonStyle(.plain)
                        .popoverFont(10.5, weight: .semibold)
                        .foregroundStyle(theme.textSecondary)
                    Button("Delete", action: onConfirmDelete)
                        .buttonStyle(.plain)
                        .popoverFont(10.5, weight: .semibold)
                        .foregroundStyle(theme.statusCritical)
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(theme.cardGradient)
                .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.glassBorder, lineWidth: theme.isOutlined ? theme.cardBorderWidth : 0.5))
        )
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { hovering in withAnimation(.easeInOut(duration: 0.12)) { isHovering = hovering } }
        .contextMenu {
            Button("Copy with Touch ID", action: onCopy)
            Button("Edit…", action: onEdit)
            Divider()
            Button("Delete…", role: .destructive, action: onAskDelete)
        }
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .popoverFont(10.5, weight: .medium)
                .foregroundStyle(theme.textTertiary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// fork: the Add / Edit card, drawn inside the popover in place of the list.
struct APIKeyEditorCard: View {
    @Binding var draft: APIKeyDraft
    let onCancel: () -> Void
    let onSave: (APIKeyDraft) -> Void

    @Environment(\.appTheme) private var theme
    @State private var reveal = false
    @FocusState private var focusedField: Field?

    private enum Field { case customName, key, note }

    private var canSave: Bool {
        let hasKey = !draft.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasName = draft.provider != .custom || !draft.customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasName && (hasKey || draft.isEditing)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(draft.isEditing ? "Edit API Key" : "Add API Key")
                    .popoverFont(15, weight: .bold)
                    .foregroundStyle(theme.textPrimary)
                Text("Encrypted in macOS Keychain")
                    .popoverFont(10.5, weight: .medium)
                    .foregroundStyle(theme.textTertiary)
            }

            field("Provider") {
                Picker("Provider", selection: $draft.provider) {
                    ForEach(APIKeyProvider.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if draft.provider == .custom {
                field("Name") {
                    TextField("Provider name", text: $draft.customName)
                        .textFieldStyle(.plain)
                        .focused($focusedField, equals: .customName)
                        .boxed(theme)
                }
            }

            field("API Key") {
                HStack(spacing: 6) {
                    Group {
                        if reveal {
                            TextField(draft.isEditing ? "Leave blank to keep the current key" : "Paste key", text: $draft.key)
                        } else {
                            SecureField(draft.isEditing ? "Leave blank to keep the current key" : "Paste key", text: $draft.key)
                        }
                    }
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .focused($focusedField, equals: .key)
                    .autocorrectionDisabled()

                    Button {
                        reveal.toggle()
                    } label: {
                        Image(systemName: reveal ? "eye.slash" : "eye")
                            .foregroundStyle(theme.textTertiary)
                            .frame(width: 20, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(reveal ? "Hide key" : "Show key")
                    .accessibilityLabel(reveal ? "Hide key" : "Show key")
                }
                .boxed(theme)
            }

            field("Purpose / Note") {
                TextField("e.g. Classroom live transcription", text: $draft.note)
                    .textFieldStyle(.plain)
                    .focused($focusedField, equals: .note)
                    .boxed(theme)
            }

            HStack(spacing: 8) {
                Button(action: onCancel) {
                    Text("Cancel")
                        .popoverFont(12, weight: .semibold)
                        .foregroundStyle(theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 9).fill(theme.glassBackground))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(theme.glassBorder, lineWidth: 0.5))
                        .contentShape(RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)

                Button {
                    onSave(draft)
                } label: {
                    Text("Save to Keychain")
                        .popoverFont(12, weight: .semibold)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color(nsColor: .controlAccentColor)))
                        .contentShape(RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.5)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(theme.cardGradient)
                .shadow(color: .black.opacity(0.06), radius: 4, y: 2)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.glassBorder, lineWidth: theme.isOutlined ? theme.cardBorderWidth : 0.5))
        )
        .onAppear { focusedField = draft.provider == .custom ? .customName : .key }
        .onDisappear { reveal = false }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .popoverFont(10.5, weight: .semibold)
                .foregroundStyle(theme.textSecondary)
            content()
        }
    }
}

private extension View {
    /// A text field's rounded box in the theme's glass.
    func boxed(_ theme: any AppThemeProvider) -> some View {
        padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(theme.glassBackground))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(theme.glassBorder, lineWidth: 0.5))
    }
}

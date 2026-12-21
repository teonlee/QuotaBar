import SwiftUI
import AppKit
import Providers

/// One `Setting`, drawn by its kind — a picker for a choice, a secure field
/// for a secret, a text field otherwise, with the default as its placeholder.
/// A folder gets the native *Choose…* panel beside its field. *Add Account*
/// and a provider's settings section both draw it.
struct SettingField: View {
    let setting: Setting
    @Binding var value: String
    /// What an empty secret field says — *Saved in Keychain* once a key is kept.
    var secretPlaceholder: String?
    @Environment(\.appTheme) private var theme

    /// Whether the field is a folder, chosen with the native panel.
    static func offersFolderPicker(_ setting: Setting) -> Bool {
        if case .path = setting.kind { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(setting.label).font(.callout).foregroundStyle(theme.textSecondary)
            switch setting.kind {
            case .choice(let options):
                Picker(setting.label, selection: $value) {
                    ForEach(options) { Text($0.label).tag($0.id) }
                }
                .labelsHidden()
            case .secret:
                SecureField(secretPlaceholder ?? setting.label, text: $value)
                    .textFieldStyle(.roundedBorder)
            case .path:
                HStack(spacing: 6) {
                    TextField(setting.default ?? setting.label, text: $value)
                        .textFieldStyle(.roundedBorder)
                    Button("Choose…") {
                        FolderPicker.choose(message: "Choose \(setting.label).", prompt: "Choose",
                                            startingAt: value.isEmpty ? setting.default : value) { value = $0.path }
                    }
                    .help("Choose the folder in Finder")
                }
            case .text:
                TextField(setting.default ?? setting.label, text: $value)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }
}

/// The native *Choose Folder…* panel — hidden folders shown, since a login
/// usually lives in one (`~/.codex`, `~/.gemini`).
enum FolderPicker {
    @MainActor
    static func choose(message: String, prompt: String, startingAt start: String? = nil, then chosen: @escaping (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.showsHiddenFiles = true
        panel.prompt = prompt
        panel.message = message
        if let start, !start.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: NSString(string: start).expandingTildeInPath, isDirectory: true)
        }
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            chosen(url)
        }
    }
}

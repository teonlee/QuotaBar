import SwiftUI

/// fork: the popover's two top-level sections. Subscriptions is the popover as
/// it always was; API Keys is the Keychain vault.
enum PopoverSection: String, CaseIterable, Identifiable {
    case subscriptions
    case apiKeys

    var id: String { rawValue }

    var title: String {
        switch self {
        case .subscriptions: "Subscriptions"
        case .apiKeys: "API Keys"
        }
    }
}

/// fork: the popover's top row — a compact segmented control, and on the API
/// Keys view a subtle fingerprint saying copies need Touch ID.
struct PopoverSectionSwitcher: View {
    @Binding var selection: PopoverSection

    @Environment(\.appTheme) private var theme
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(PopoverSection.allCases) { section in
                    segment(section)
                }
            }
            .padding(2)
            .background(theme.controlShape.fill(theme.glassBackground))
            .overlay(theme.controlShape.stroke(theme.glassBorder, lineWidth: theme.isOutlined ? theme.cardBorderWidth * 0.8 : 0.5))
            .accessibilityRepresentation {
                Picker("Section", selection: $selection) {
                    ForEach(PopoverSection.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Spacer(minLength: 0)

            if selection == .apiKeys {
                Image(systemName: "touchid")
                    .popoverFont(15, weight: .regular)
                    .foregroundStyle(theme.textTertiary)
                    .help("Copying a key asks for Touch ID or your password")
                    .accessibilityLabel("Protected by Touch ID")
                    .transition(.opacity)
            }
        }
    }

    private func segment(_ section: PopoverSection) -> some View {
        let isOn = selection == section
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = section }
        } label: {
            Text(section.title)
                .popoverFont(11, weight: isOn ? .semibold : .medium)
                .foregroundStyle(isOn ? theme.textPrimary : theme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background {
                    if isOn {
                        theme.controlShape
                            .fill(theme.cardGradient)
                            .shadow(color: .black.opacity(0.08), radius: 1.5, y: 0.5)
                            .overlay(theme.controlShape.stroke(theme.glassBorder, lineWidth: theme.isOutlined ? theme.cardBorderWidth * 0.8 : 0))
                            .matchedGeometryEffect(id: "thumb", in: thumb)
                    }
                }
                .contentShape(theme.controlShape)
        }
        .buttonStyle(.plain)
    }
}

import SwiftUI
import Domain

struct SetupWizardView: View {
    static let windowID = "setup-wizard"

    let monitor: QuotaMonitor
    let settings: AppSettings
    let firstRun: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var choosingSlots = false
    @State private var compact = false
    @State private var slots: [MenuBarCompactSlot] = []
    /// Logins the person removed a slot for, saved as dismissed on Finish.
    @State private var removedLogins: [String] = []

    private var availableProviders: [ProductTab] {
        let pinned = Set(slots.map(\.providerId))
        return monitor.productTabs.filter { $0.isEnabled || pinned.contains($0.id) }
    }

    private var canFinish: Bool {
        !compact || (!slots.isEmpty && slots.allSatisfy {
            !$0.providerId.isEmpty && !$0.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(choosingSlots ? "Step 2 of 2 · Menu Bar" : "Step 1 of 2 · Providers")
                .font(.headline)
                .padding()

            Divider()

            Group {
                if choosingSlots {
                    slotEditor
                } else {
                    ProvidersPane(monitor: monitor)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            HStack {
                if choosingSlots {
                    Button("Back") { choosingSlots = false }
                    Spacer()
                    Button("Finish", action: finish)
                        .disabled(!canFinish)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Spacer()
                    Button("Next: Menu Bar") { choosingSlots = true }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding()
        }
        .frame(minWidth: 690, minHeight: 480)
        .onAppear {
            slots = settings.menuBarCompactSlots
            compact = !slots.isEmpty
            removedLogins = []
            choosingSlots = false
        }
    }

    private var slotEditor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Use compact menu bar slots", isOn: $compact)
                if compact {
                    if availableProviders.isEmpty {
                        Text("Go back and enable a provider to add a slot.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(slots.indices, id: \.self) { index in
                        slotRow(index)
                    }
                    Button("Add Slot", systemImage: "plus", action: addSlot)
                        .disabled(availableProviders.isEmpty)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func slotRow(_ index: Int) -> some View {
        let slot = slots[index]
        let product = availableProviders.first { $0.id == slot.providerId }
        return HStack(spacing: 10) {
            TextField("Label", text: $slots[index].label, prompt: Text("Label"))
                .labelsHidden()
                .frame(width: 56)

            Picker("Provider", selection: Binding(
                get: { slots[index].providerId },
                set: { id in
                    slots[index].providerId = id
                    slots[index].account = ""
                }
            )) {
                if product == nil { Text(slot.providerId).tag(slot.providerId) }
                ForEach(availableProviders) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
            .frame(width: 155)

            Picker("Account", selection: $slots[index].account) {
                Text("Automatic").tag("")
                if !slot.account.isEmpty, product?.logins.contains(where: { $0.id == slot.account }) != true {
                    Text(settings.shown(slot.account)).tag(slot.account)
                }
                ForEach(product?.logins ?? []) { login in
                    Text(login.isDefault ? "Default Account" : settings.shown(login.displayName)).tag(login.id)
                }
            }
            .labelsHidden()

            Button { slots.swapAt(index, index - 1) } label: { Image(systemName: "chevron.up") }
                .disabled(index == 0)
                .accessibilityLabel("Move slot up")
            Button { slots.swapAt(index, index + 1) } label: { Image(systemName: "chevron.down") }
                .disabled(index + 1 == slots.count)
                .accessibilityLabel("Move slot down")
            Button("Remove", systemImage: "minus.circle") { removeSlot(at: index) }
                .labelStyle(.iconOnly)
                .accessibilityLabel("Remove slot")
        }
    }

    private func addSlot() {
        guard let provider = availableProviders.first else { return }
        slots.append(MenuBarCompactSlot(label: String(provider.name.prefix(4)), providerId: provider.id))
    }

    /// Removing a slot dismisses the login it showed, so the slot sync won't add it back.
    private func removeSlot(at index: Int) {
        let lineup = monitor.menuBarSlotLogins(slots: slots)
        if let dismissal = MenuBarSlotAutoSync.dismissal(ofSlotAt: index, in: slots, lineup: lineup) {
            removedLogins.append(dismissal)
        }
        slots.remove(at: index)
    }

    private func finish() {
        // Turning compact off is not a dismissal: the logins come back when it's on again.
        if compact {
            settings.menuBarDismissedSlots = MenuBarSlotAutoSync.dismissed(
                settings.menuBarDismissedSlots, adding: removedLogins, keeping: slots,
                lineup: monitor.menuBarSlotLogins(slots: slots)
            )
        }
        settings.menuBarCompactSlots = compact ? slots : []
        if firstRun { settings.backgroundSyncEnabled = true }
        settings.hasCompletedSetup = true
        dismiss()
    }
}

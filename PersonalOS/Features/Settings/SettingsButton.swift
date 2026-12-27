import SwiftUI

/// The quiet way into the settings. A dot says that something is still open there.
struct SettingsGear: View {
    /// Something besides the synchronisation itself is waiting for the user.
    var isWaiting = false
    let action: () -> Void

    // Optional, because previews have none.
    @Environment(SyncStore.self) private var sync: SyncStore?

    private var needsAttention: Bool { isWaiting || sync?.needsAttention ?? false }

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape")
                .font(.body)
                .foregroundStyle(.secondary)
                .overlay(alignment: .topTrailing) {
                    Circle()
                        .fill(.orange)
                        .frame(width: 8, height: 8)
                        .offset(x: 3, y: -2)
                        .opacity(needsAttention ? 1 : 0)
                }
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .animation(.pageChange, value: needsAttention)
        .accessibilityLabel("Einstellungen")
        .accessibilityValue(needsAttention ? "Synchronisation offen" : "")
        .accessibilityIdentifier("settings")
    }
}

/// The gear together with its window, for the iPad's pages.
struct SettingsButton: View {
    @State private var isOpen = false

    var body: some View {
        SettingsGear { isOpen = true }
            .sheet(isPresented: $isOpen) { SettingsView() }
    }
}

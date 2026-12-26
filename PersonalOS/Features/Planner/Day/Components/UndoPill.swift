import SwiftUI

/// Appears briefly after a deletion.
struct UndoPill: View {
    let message: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Text(message)
                .foregroundStyle(.secondary)
            Button("Rückgängig", action: onUndo)
                .fontWeight(.semibold)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("undo")
        }
        .font(.subheadline)
        .padding(.horizontal, 20)
        .frame(height: 48)
        .glassEffect(.regular, in: .capsule)
    }
}

#Preview("Undo") {
    UndoPill(message: "Block gelöscht") {}
        .padding(40)
}

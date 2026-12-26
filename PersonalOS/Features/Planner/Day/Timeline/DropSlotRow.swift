import SwiftUI

/// Hints at an empty phase while planning. Dropping works anywhere in the timeline, not only here.
struct DropSlotRow: View {
    let isLast: Bool

    var body: some View {
        HStack(spacing: 0) {
            ThreadLine()
                .opacity(isLast ? 0 : 1)
                .frame(width: Metrics.threadColumnWidth)
            Text("Block hierher ziehen")
                .font(.subheadline)
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)
        }
        .frame(height: Metrics.slotHeight)
        .contentShape(.rect)
        .accessibilityIdentifier("slot")
    }
}

#Preview("Ablagefläche") {
    DropSlotRow(isLast: false).padding(40)
}

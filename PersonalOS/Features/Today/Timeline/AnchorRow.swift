import SwiftUI

/// An anchor: a node on the thread with a name. No time, no duration, no card.
struct AnchorRow: View {
    let anchor: Anchor
    let isFirst: Bool
    let isLast: Bool
    let isEditing: Bool
    let onRename: (String) -> Void

    @State private var draft = ""
    @State private var isRenaming = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            node
            title
            Spacer(minLength: 0)
        }
        .frame(height: Metrics.anchorHeight)
        .contentShape(.rect)
        .contentShape(.dragPreview, .rect(cornerRadius: Metrics.blockCornerRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("anchor")
        .onChange(of: isFocused) { _, focused in
            if !focused { commit() }
        }
        .onChange(of: isEditing) { _, editing in
            if !editing { commit() }
        }
    }

    private var node: some View {
        ZStack {
            VStack(spacing: Metrics.anchorNodeSize) {
                ThreadLine().opacity(isFirst ? 0 : 1)
                ThreadLine().opacity(isLast ? 0 : 1)
            }
            Image(systemName: anchor.symbol)
                .font(.callout.weight(.medium))
                .foregroundStyle(PaletteTool.anchor.tint)
                .frame(width: Metrics.anchorNodeSize, height: Metrics.anchorNodeSize)
                .background(PaletteTool.anchor.tint.opacity(0.12), in: .circle)
        }
        .frame(width: Metrics.threadColumnWidth)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var title: some View {
        if isRenaming {
            TextField("Name", text: $draft)
                .font(.title3.weight(.semibold))
                .submitLabel(.done)
                .focused($isFocused)
                .onSubmit(commit)
                // Not in onAppear: the field has to be in the list before it can take the keyboard.
                .task { isFocused = true }
        } else if isEditing {
            Button {
                draft = anchor.name
                isRenaming = true
            } label: {
                name.frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Umbenennen")
        } else {
            name
        }
    }

    private var name: some View {
        Text(anchor.name)
            .font(.title3.weight(.semibold))
            .lineLimit(1)
    }

    private func commit() {
        guard isRenaming else { return }
        isRenaming = false
        onRename(draft)
    }
}

/// A segment of the vertical thread. It is interrupted wherever a pause sits.
struct ThreadLine: View {
    var body: some View {
        Rectangle()
            .fill(.quaternary)
            .frame(width: 1.5)
            .frame(maxHeight: .infinity)
    }
}

#Preview("Anker") {
    VStack(spacing: 0) {
        AnchorRow(anchor: Anchor(name: "Frühstück", symbol: "cup.and.saucer"), isFirst: true, isLast: false, isEditing: true) { _ in }
        AnchorRow(anchor: Anchor(name: "Mittagessen", symbol: "fork.knife"), isFirst: false, isLast: false, isEditing: true) { _ in }
        AnchorRow(anchor: Anchor(name: "Abendessen", symbol: "moon"), isFirst: false, isLast: true, isEditing: false) { _ in }
    }
    .padding(40)
}

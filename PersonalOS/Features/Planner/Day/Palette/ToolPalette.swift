import SwiftUI

/// The floating tool palette. Vertical beside the timeline, horizontal in compact widths.
struct ToolPalette: View {
    let axis: Axis
    /// Alternative to dragging for VoiceOver and Switch Control.
    let onAppend: (PaletteTool) -> Void

    var body: some View {
        let layout = axis == .vertical
            ? AnyLayout(VStackLayout(spacing: 4))
            : AnyLayout(HStackLayout(spacing: 4))

        layout {
            ForEach(PaletteTool.allCases) { tool in
                PaletteToolView(tool: tool)
                    .draggable(tool) {
                        // Same tile, same size, but opaque: lifted off the glass it would look washed out.
                        PaletteToolView(tool: tool, isLifted: true)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tool.title)
                    .accessibilityHint("In die Timeline ziehen")
                    .accessibilityAction(named: "Am Ende einfügen") { onAppend(tool) }
                    .accessibilityIdentifier("palette-\(tool.rawValue)")
            }
        }
        .padding(8)
        .glassEffect(.regular, in: .rect(cornerRadius: 36, style: .continuous))
    }
}

/// One tool. The whole tile is the drag source, which suits the Pencil's precise tip as well as a finger.
private struct PaletteToolView: View {
    let tool: PaletteTool
    var isLifted = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: tool.symbol)
                .font(.title2.weight(.medium))
                .foregroundStyle(tool.tint)
                .frame(width: 52, height: 52)
                .background(tool.tint.opacity(0.14), in: .circle)
            Text(tool.title)
                .font(.caption.weight(.medium))
                .foregroundStyle(isLifted ? .primary : .secondary)
        }
        .frame(width: Metrics.paletteWidth - 16, height: 100)
        .background(isLifted ? Color.blockBackground : .clear, in: .rect(cornerRadius: 28))
        .contentShape(.rect(cornerRadius: 28))
        .contentShape(.dragPreview, .rect(cornerRadius: 28))
        .hoverEffect(.highlight)
    }
}

#Preview("Werkzeugpalette") {
    HStack(spacing: 60) {
        ToolPalette(axis: .vertical) { _ in }
        ToolPalette(axis: .horizontal) { _ in }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.pageBackground)
}

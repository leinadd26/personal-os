import SwiftUI

/// An anchor: a node on the thread with a name, and on the right when the phase after it starts.
struct AnchorRow: View {
    let anchor: Anchor
    let isFirst: Bool
    let isLast: Bool
    let isEditing: Bool
    /// The times of the whole plan, `nil` where none are shown.
    var forecast: DayForecast?
    /// The hint belongs to the order of the plan, so it leaves while that is being changed.
    var hidesHint = false
    /// The name being typed, or `nil` while it is not being renamed.
    var draft: Binding<String>?
    var onStartRenaming: () -> Void = {}
    var onCommit: () -> Void = {}
    var onChooseSymbol: (String) -> Void = { _ in }
    var onChooseStart: (PhaseStart?) -> Void = { _ in }

    @State private var isChoosingSymbol = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let hint { hintRow(hint) }
            HStack(spacing: 0) {
                node
                title
                Spacer(minLength: 12)
                if let forecast, let phase {
                    PhaseStartControl(phase: phase, forecast: forecast, anchorName: anchor.name, isFirst: isFirst, isEditing: isEditing, onChoose: onChooseStart)
                        .layoutPriority(1)
                }
            }
            .frame(height: Metrics.anchorHeight)
        }
        .contentShape(.rect)
        .contentShape(.dragPreview, .rect(cornerRadius: Metrics.blockCornerRadius, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("anchor")
        .onChange(of: isFocused) { _, focused in
            if !focused { onCommit() }
        }
        .onChange(of: isEditing) { _, editing in
            if !editing { isChoosingSymbol = false }
        }
    }

    // MARK: Hint

    private var phase: DayForecast.Phase? { forecast?.anchors[anchor.id] }

    private var hint: PhaseHint? {
        guard let forecast, let phase else { return nil }
        return PhaseHint(phase, in: forecast, isEditing: isEditing)
    }

    /// Above the time it explains, right below the phase that ends here.
    private func hintRow(_ hint: PhaseHint) -> some View {
        HStack(spacing: 0) {
            ThreadLine()
                .opacity(isFirst ? 0 : 1)
                .frame(width: Metrics.threadColumnWidth)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            Text(hint.text)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(hint.isMoved ? Color.movedTime : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .contentTransition(.numericText())
                .padding(.trailing, 4)
                .opacity(hidesHint ? 0 : 1)
                .animation(.easeInOut(duration: 0.18), value: hidesHint)
                .accessibilityIdentifier("phase-hint")
        }
        .frame(minHeight: Metrics.hintHeight)
        .transition(.opacity)
    }

    private var node: some View {
        ZStack {
            VStack(spacing: Metrics.anchorNodeSize) {
                ThreadLine().opacity(isFirst ? 0 : 1)
                ThreadLine().opacity(isLast ? 0 : 1)
            }
            .accessibilityHidden(true)
            // The two look the same, so they are swapped without a transition.
            if isEditing {
                symbolButton.transition(.identity)
            } else {
                symbol.accessibilityHidden(true).transition(.identity)
            }
        }
        .frame(width: Metrics.threadColumnWidth)
    }

    /// A button with a popover, not a menu: a menu also opens on holding,
    /// which has to stay free for moving the anchor.
    private var symbolButton: some View {
        Button { isChoosingSymbol = true } label: {
            symbol
                .frame(width: Metrics.threadColumnWidth, height: Metrics.anchorHeight)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Symbol")
        .accessibilityValue(Anchor.symbols.first { $0.id == anchor.symbol }?.name ?? "")
        .accessibilityIdentifier("anchor-symbol")
        // Above the row, so that the anchor's name stays readable.
        .popover(isPresented: $isChoosingSymbol, arrowEdge: .bottom) {
            AnchorSymbolPicker(selection: anchor.symbol) { symbol in
                isChoosingSymbol = false
                onChooseSymbol(symbol)
            }
            .presentationCompactAdaptation(.popover)
        }
    }

    private var symbol: some View {
        Image(systemName: anchor.symbol)
            .font(.callout.weight(.medium))
            .contentTransition(.symbolEffect(.replace))
            .foregroundStyle(PaletteTool.anchor.tint)
            .frame(width: Metrics.anchorNodeSize, height: Metrics.anchorNodeSize)
            .background(PaletteTool.anchor.tint.opacity(0.12), in: .circle)
    }

    @ViewBuilder
    private var title: some View {
        if let draft {
            TextField("Name", text: draft)
                .font(.title3.weight(.semibold))
                .submitLabel(.done)
                .focused($isFocused)
                .onSubmit(onCommit)
                // Not in onAppear: the field has to be in the list before it can take the keyboard.
                .task { isFocused = true }
        } else if isEditing {
            Button(action: onStartRenaming) {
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
}

/// The motifs side by side, the current one filled.
struct AnchorSymbolPicker: View {
    let selection: String
    let onChoose: (String) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Anchor.symbols) { symbol in
                let isSelected = symbol.id == selection
                Button { onChoose(symbol.id) } label: {
                    Image(systemName: symbol.id)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(PaletteTool.anchor.tint))
                        .frame(width: 44, height: 44)
                        .background(isSelected ? PaletteTool.anchor.tint : .clear, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityLabel(symbol.name)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("symbol-\(symbol.id)")
            }
        }
        .padding(12)
    }
}

#Preview("Ankersymbole") {
    AnchorSymbolPicker(selection: "moon") { _ in }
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
        AnchorRow(anchor: Anchor(name: "Frühstück", symbol: "cup.and.saucer"), isFirst: true, isLast: false, isEditing: true)
        AnchorRow(anchor: Anchor(name: "Mittagessen", symbol: "fork.knife"), isFirst: false, isLast: false, isEditing: true)
        AnchorRow(anchor: Anchor(name: "Abendessen", symbol: "moon"), isFirst: false, isLast: true, isEditing: false)
    }
    .padding(40)
}

#Preview("Anker mit Zeiten") {
    let plan = DayPlan.timed()
    VStack(spacing: 0) {
        ForEach([true, false], id: \.self) { isEditing in
            ForEach(plan.items.compactMap(\.anchor)) { anchor in
                AnchorRow(anchor: anchor, isFirst: false, isLast: false, isEditing: isEditing, forecast: DayForecast(plan))
            }
        }
    }
    .padding(40)
}

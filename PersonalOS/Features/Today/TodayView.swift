import SwiftUI

/// The Today page: one page, two states. The same views stay on screen in both,
/// so a single spring can carry the whole change.
struct TodayView: View {
    let store: TodayStore

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase

    private var isCompact: Bool { horizontalSizeClass == .compact }

    var body: some View {
        VStack(spacing: isCompact ? 12 : 20) {
            TodayHeader(date: store.plan.date, isPlanning: store.isPlanning) {
                withAnimation(.planTransition) { store.toggleMode() }
            }
            workspace
        }
        .frame(maxWidth: contentWidth)
        .padding(.horizontal, Metrics.pagePadding(isCompact: isCompact))
        .padding(.top, isCompact ? 8 : 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.pageBackground.ignoresSafeArea() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.startNewDayIfNeeded() }
        }
    }

    private var workspace: some View {
        HStack(spacing: Metrics.paletteGap) {
            timeline

            if store.isPlanning && !isCompact {
                palette(.vertical)
                    .transition(.paletteExit(.trailing))
            }
        }
        .safeAreaInset(edge: .bottom) {
            if store.isPlanning && isCompact {
                palette(.horizontal)
                    .padding(.bottom, 8)
                    .transition(.paletteExit(.bottom))
            }
        }
    }

    private var timeline: some View {
        DayTimelineView(store: store, leadingGutter: Metrics.pagePadding(isCompact: isCompact))
            .frame(maxWidth: Metrics.timelineMaxWidth)
            .ignoresSafeArea(.container, edges: isCompact ? [] : .bottom)
            .overlay(alignment: .top) { topFade }
            .overlay(alignment: .bottom) { undoPill }
    }

    private func palette(_ axis: Axis) -> some View {
        ToolPalette(axis: axis) { tool in
            withAnimation(.planEdit) { store.append(tool) }
        }
    }

    /// Lets blocks dissolve below the header instead of being cut off.
    private var topFade: some View {
        LinearGradient(
            colors: [.pageBackground, .pageBackground.opacity(0)],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 16)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var undoPill: some View {
        if let removal = store.lastRemoval {
            UndoPill(message: removal.item.isAnchor ? "Anker gelöscht" : "Block gelöscht") {
                withAnimation(.planEdit) { store.undoRemoval() }
            }
            .padding(.bottom, 20)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: removal.id) {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                withAnimation(.planEdit) { store.dismissUndo(removal.id) }
            }
        }
    }

    /// Header and workspace share this width, so both glide to the centre together.
    private var contentWidth: CGFloat {
        guard store.isPlanning, !isCompact else { return Metrics.timelineMaxWidth }
        return Metrics.timelineMaxWidth + Metrics.paletteGap + Metrics.paletteWidth
    }
}

private extension AnyTransition {
    static func paletteExit(_ edge: Edge) -> AnyTransition {
        .offset(x: edge == .trailing ? 80 : 0, y: edge == .bottom ? 80 : 0)
            .combined(with: .scale(scale: 0.92))
            .combined(with: .opacity)
    }
}

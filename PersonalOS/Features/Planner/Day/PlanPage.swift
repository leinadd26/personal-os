import SwiftUI

/// Header, timeline, palette and undo of one plan: the page of a day and of a template alike.
/// One page, two states. The same views stay on screen in both, so a single spring can carry the whole change.
struct PlanPage<Header: View>: View {
    let store: DayStore
    /// Upright, the iPad has height to spare.
    let isUpright: Bool
    /// Room on the left for a list beside the plan.
    var leadingInset: CGFloat = 0
    /// Shown instead of a day without a plan.
    var isEmpty = false
    @ViewBuilder let header: Header

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isCompact: Bool { horizontalSizeClass == .compact }

    var body: some View {
        VStack(spacing: headerGap) {
            header
                // As wide as the navigation above it, in both states. So title and buttons stay in line
                // with it and only the timeline moves to the centre.
                .frame(maxWidth: .infinity)
                .background { headerCover }
                .zIndex(1)

            if isEmpty {
                ContentUnavailableView("Kein Plan", systemImage: "calendar", description: Text("Für diesen Tag wurde nichts geplant."))
                    .accessibilityIdentifier("no-plan")
            } else {
                workspace.frame(maxWidth: contentWidth)
            }
        }
        .padding(.leading, leadingInset)
        .frame(maxWidth: Metrics.pageMaxWidth)
        .padding(.horizontal, Metrics.pagePadding(isCompact: isCompact))
        .padding(.top, Metrics.navigationGap(isCompact: isCompact, isUpright: isUpright))
        // The keyboard may cover the palette, but must not push the header out of the page.
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
    }

    private var workspace: some View {
        timeline
            // Above the timeline: only a full swipe reaches the palette, and it passes beneath the glass.
            .overlay(alignment: .trailing) { sidePalette }
            .padding(.trailing, showsSidePalette ? Metrics.paletteGap + Metrics.paletteWidth : 0)
            .safeAreaInset(edge: .bottom) {
                if store.isPlanning && isCompact {
                    palette(.horizontal)
                        .padding(.bottom, 8)
                        .transition(.paletteExit(.bottom))
                }
            }
    }

    private var showsSidePalette: Bool { store.isPlanning && !isCompact }

    /// The container outlives the palette. So the keyboard moves the palette neither while it is
    /// open nor when it closes together with the plan.
    private var sidePalette: some View {
        ZStack {
            if showsSidePalette {
                palette(.vertical)
                    .transition(.paletteExit(.trailing))
            }
        }
        .frame(width: Metrics.paletteWidth)
        .frame(minHeight: 0, maxHeight: .infinity)
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .offset(x: Metrics.paletteGap + Metrics.paletteWidth)
    }

    private var timeline: some View {
        DayTimelineView(store: store)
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

    private var headerGap: CGFloat { isCompact ? 12 : isUpright ? 36 : 28 }

    /// The timeline does not clip, so the header hides blocks that scroll up behind it.
    /// Wider than the page, because swiped blocks leave the content width.
    private var headerCover: some View {
        Color.pageBackground
            .padding(.horizontal, -Metrics.swipeOverflow)
            // Up past the status bar: a fast scroll carries rows beyond the header.
            .padding(.top, -200)
            .padding(.bottom, -headerGap)
    }

    /// Lets blocks dissolve below the header instead of being cut off.
    private var topFade: some View {
        LinearGradient(
            colors: [.pageBackground, .pageBackground.opacity(0)],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 16)
        .padding(.horizontal, -Metrics.swipeOverflow)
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
                try? await Task.sleep(for: .seconds(LaunchScenario.undoSeconds))
                guard !Task.isCancelled else { return }
                withAnimation(.planEdit) { store.dismissUndo(removal.id) }
            }
        }
    }

    /// Without the palette, the timeline glides to the centre.
    private var contentWidth: CGFloat {
        guard store.isPlanning, !isCompact else { return Metrics.timelineMaxWidth }
        return Metrics.pageMaxWidth
    }
}

private extension AnyTransition {
    static func paletteExit(_ edge: Edge) -> AnyTransition {
        .offset(x: edge == .trailing ? 80 : 0, y: edge == .bottom ? 80 : 0)
            .combined(with: .scale(scale: 0.92))
            .combined(with: .opacity)
    }
}

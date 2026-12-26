import SwiftUI

/// The planner: its three destinations at the top left, and the chosen day or the calendar below.
struct PlannerView: View {
    let planner: PlannerStore

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    /// Measured here, so that a day has its final layout from the first moment.
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            PlannerNavigation(selection: planner.destination) { destination in
                change { planner.go(to: destination) }
            }
            // The same place on every page, whatever the width of its content.
            .frame(maxWidth: Metrics.pageMaxWidth, alignment: .leading)
            .padding(.horizontal, Metrics.pagePadding(isCompact: horizontalSizeClass == .compact))
            // Above the area with which a day hides blocks that scroll out at the top.
            .zIndex(1)

            page
        }
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background { Color.pageBackground.ignoresSafeArea() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refresh()
            } else {
                planner.commitOpenInput()
            }
            planner.retrySaving()
        }
        // Also covers a changed clock or time zone.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refresh()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(planner.timeUntilMidnight + 0.2))
                if !Task.isCancelled { refresh() }
            }
        }
    }

    @ViewBuilder
    private var page: some View {
        switch planner.page {
        case .day(let day):
            DayView(
                store: planner.store(for: day),
                isUnsaved: planner.unsavedDays.contains(day),
                // Told by the width, because the keyboard changes the height.
                isUpright: width < 1100,
                onBack: planner.cameFromCalendar ? { change { planner.go(to: .calendar) } } : nil
            )
            // Every day is a page of its own: open menus and questions never carry over to another date.
            .id(day)
            .transition(.opacity)
        case .calendar:
            MonthView(planner: planner) { day in
                change { planner.open(day) }
            }
            .transition(.opacity)
        }
    }

    private func refresh() {
        change { planner.refreshToday() }
    }

    private func change(_ action: @escaping @MainActor () -> Void) {
        afterTyping(planner.isTyping) {
            withAnimation(.easeInOut(duration: 0.22), action)
        }
    }
}

/// Quiet text buttons, clearly below the app's own navigation. Only the selection has a surface.
struct PlannerNavigation: View {
    let selection: PlannerStore.Destination
    let onSelect: (PlannerStore.Destination) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(PlannerStore.Destination.allCases) { destination in
                let isSelected = destination == selection
                Button { onSelect(destination) } label: {
                    Text(destination.title)
                        .font(.subheadline.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(.fill.tertiary.opacity(isSelected ? 1 : 0), in: .capsule)
                        .frame(height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("destination-\(destination.rawValue)")
            }
        }
    }
}

private extension PlannerStore.Destination {
    var title: String {
        switch self {
        case .today: "Heute"
        case .tomorrow: "Morgen"
        case .calendar: "Kalender"
        }
    }
}

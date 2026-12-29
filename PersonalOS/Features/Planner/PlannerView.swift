import SwiftUI

/// The planner: its three destinations at the top left, and the chosen day or the calendar below.
struct PlannerView: View {
    let planner: PlannerStore
    var todos = TodoStore()
    var desk = TodoDesk()

    @State private var templateSource: TemplateSource?
    /// Measured here, so that a day has its final layout from the first moment.
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            SectionNavigation(
                items: PlannerStore.Destination.allCases,
                selection: planner.destination,
                title: \.title,
                identifier: { "destination-\($0.rawValue)" },
                onSelect: { destination in change { planner.go(to: destination) } }
            ) {
                if case .day(let day) = planner.page {
                    DayTodosButton(day: day, todos: todos, desk: desk)
                        .padding(.trailing, 4)
                        .transition(.opacity)
                }
                SettingsButton()
            }

            page
        }
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background { Color.pageBackground.ignoresSafeArea() }
        // Not part of the day: it stays open, with the plan it was opened for, even if the date changes.
        .sheet(item: $templateSource) { source in
            SaveTemplateSheet(items: source.items)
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
                onBack: planner.cameFromCalendar ? { change { planner.go(to: .calendar) } } : nil,
                onSaveAsTemplate: { saveAsTemplate(planner.store(for: day)) }
            )
            // Every day is a page of its own: open menus and questions never carry over to another date.
            .id(day)
            .transition(.opacity)
        case .calendar:
            MonthView(planner: planner, todos: todos) { day in
                change { planner.open(day) }
            }
            .transition(.opacity)
        }
    }

    private func saveAsTemplate(_ store: DayStore) {
        afterTyping(store.renaming != nil) {
            store.commitRenaming()
            templateSource = TemplateSource(items: store.plan.items)
        }
    }

    private func change(_ action: @escaping @MainActor () -> Void) {
        afterTyping(planner.isTyping) {
            withAnimation(.pageChange, action)
        }
    }
}

/// The plan as it was when saving it as a template began.
private struct TemplateSource: Identifiable {
    let id = UUID()
    let items: [PlanItem]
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

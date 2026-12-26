import SwiftUI

/// The plan of one day, the same page for every date.
struct DayView: View {
    let store: DayStore
    var isUnsaved = false
    var isUpright = false
    /// The way back to the calendar, if the day was opened there.
    var onBack: (() -> Void)?
    var onSaveAsTemplate: () -> Void = {}

    @State private var templateToConfirm: DayTemplate?

    var body: some View {
        PlanPage(
            store: store,
            isUpright: isUpright,
            isEmpty: store.isReadOnly && store.status == .draft && store.plan.isUntouched
        ) {
            DayHeader(
                store: store,
                isUnsaved: isUnsaved,
                isUpright: isUpright,
                onBack: onBack,
                onChooseTemplate: choose,
                onSaveAsTemplate: onSaveAsTemplate
            )
        }
        .alert(
            templateToConfirm.map { "„\($0.name)“ übernehmen?" } ?? "",
            isPresented: Binding(get: { templateToConfirm != nil }, set: { if !$0 { templateToConfirm = nil } }),
            presenting: templateToConfirm
        ) { template in
            Button("Plan ersetzen", role: .destructive) { apply(template) }
            Button("Abbrechen", role: .cancel) {}
        } message: { template in
            Text("Der bisherige Plan für \(store.day.fullTitle) wird durch die Vorlage „\(template.name)“ ersetzt. Das lässt sich nicht rückgängig machen. Andere Tage bleiben unverändert.")
        }
    }

    /// Only an untouched day is filled right away.
    private func choose(_ template: DayTemplate) {
        afterTyping(store.renaming != nil) {
            store.commitRenaming()
            if store.plan.isUntouched {
                apply(template)
            } else {
                templateToConfirm = template
            }
        }
    }

    private func apply(_ template: DayTemplate) {
        withAnimation(.planEdit) { store.apply(template) }
    }
}

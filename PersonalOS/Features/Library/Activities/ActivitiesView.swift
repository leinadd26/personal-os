import SwiftUI

/// Productive activities on the left, sport on the right. The column decides the kind.
struct ActivitiesView: View {
    let library: LibraryStore
    let isUpright: Bool
    let onName: (NameRequest) -> Void

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private let cardMargin: CGFloat = 20
    private var isCompact: Bool { horizontalSizeClass == .compact }

    var body: some View {
        let layout = isCompact
            ? AnyLayout(VStackLayout(spacing: 0))
            : AnyLayout(HStackLayout(alignment: .top, spacing: isUpright ? 24 : 40))
        layout {
            ForEach(BlockKind.allCases, id: \.self) { column($0) }
        }
        .frame(maxWidth: Metrics.pageMaxWidth)
        .padding(.horizontal, Metrics.pagePadding(isCompact: isCompact))
        .padding(.top, Metrics.navigationGap(isCompact: isCompact, isUpright: isUpright))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func column(_ kind: BlockKind) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: kind.symbol)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(kind.tint)
                    .accessibilityHidden(true)
                Text(kind.title)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.leading, 4)

            List {
                ForEach(library.activities(kind)) { row($0, kind: kind) }
                Button { add(kind) } label: {
                    Label("Aktivität hinzufügen", systemImage: "plus")
                        .foregroundStyle(kind.tint)
                        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                        .contentShape(.rect)
                }
                .accessibilityIdentifier("add-\(kind.rawValue)")
                .listRowBackground(Color.blockBackground)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, cardMargin, for: .scrollContent)
            .contentMargins(.top, 0, for: .scrollContent)
            // The columns stand in line with the navigation. Without any margin, the system
            // would draw the cards with square corners.
            .padding(.horizontal, -cardMargin)
            .accessibilityIdentifier("activities-\(kind.rawValue)")
        }
    }

    private func row(_ activity: Activity, kind: BlockKind) -> some View {
        Button { rename(activity, kind: kind) } label: {
            HStack {
                Text(activity.name)
                    .lineLimit(2)
                Spacer()
                Image(systemName: "pencil")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 32)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Umbenennen")
        .accessibilityIdentifier("activity-\(activity.name)")
        .listRowBackground(Color.blockBackground)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button("Archivieren", systemImage: "archivebox") {
                withAnimation(.planEdit) { library.setActivity(activity.id, archived: true) }
            }
            .tint(.orange)
        }
    }

    private func add(_ kind: BlockKind) {
        onName(NameRequest(
            title: "Neue Aktivität – \(kind.title)",
            problem: { library.activityNameProblem($0, kind: kind) },
            onSave: { library.addActivity($0, kind: kind) }
        ))
    }

    private func rename(_ activity: Activity, kind: BlockKind) {
        onName(NameRequest(
            title: "Aktivität umbenennen",
            name: activity.name,
            problem: { library.activityNameProblem($0, kind: kind, except: activity.id) },
            onSave: { library.renameActivity(activity.id, to: $0) }
        ))
    }
}

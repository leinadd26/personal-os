import SwiftUI

/// Shared measurements. Spacing follows a 4 pt grid.
enum Metrics {
    static let blockHeight: CGFloat = 92
    static let blockCornerRadius: CGFloat = 24
    static let pauseHeight: CGFloat = 44
    static let anchorHeight: CGFloat = 76
    /// The line above an anchor that says what its time depends on.
    static let hintHeight: CGFloat = 24
    static let slotHeight: CGFloat = 52

    /// Horizontal centre of the thread that connects anchors and blocks.
    /// Block and anchor symbols are centred on it.
    static let threadColumnWidth: CGFloat = 68
    static let anchorNodeSize: CGFloat = 36

    static let timelineMaxWidth: CGFloat = 820
    /// Timeline, gap and palette. The planner's navigation and the calendar share this width.
    static let pageMaxWidth = timelineMaxWidth + paletteGap + paletteWidth
    /// Wide enough for a block swiped open to the right (about 90 pt) to stay clear of the palette.
    static let paletteGap: CGFloat = 108
    static let paletteWidth: CGFloat = 112
    /// How far a swiped block may leave the timeline and still be covered by the header.
    static let swipeOverflow: CGFloat = 1000

    static func pagePadding(isCompact: Bool) -> CGFloat { isCompact ? 16 : 40 }
    /// Sets a page apart from the navigation above it.
    static func navigationGap(isCompact: Bool, isUpright: Bool) -> CGFloat { isCompact ? 12 : isUpright ? 48 : 28 }

    static func sidebarWidth(isUpright: Bool) -> CGFloat { isUpright ? 210 : 270 }
    static func sidebarGap(isUpright: Bool) -> CGFloat { isUpright ? 28 : 48 }
}

extension Animation {
    /// Another section, day or template.
    static let pageChange = Animation.easeInOut(duration: 0.22)
    /// Planning ↔ Overview. One spring drives the whole page.
    static let planTransition = Animation.spring(duration: 0.65, bounce: 0.16).speed(LaunchScenario.animationSpeed)
    /// Insert, move, duplicate, delete.
    static let planEdit = Animation.spring(duration: 0.4, bounce: 0.18)
}

extension AnyTransition {
    /// For texts that replace each other in one place: the old one is gone before the new one
    /// appears, so the two can never be read on top of each other.
    static var takingTurns: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.1)),
            removal: .opacity.animation(.easeOut(duration: 0.1))
        )
    }

    /// For what appears where a button has just been: only once the button has moved out of the way.
    static var afterTheButton: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.22)),
            removal: .opacity.animation(.easeOut(duration: 0.07))
        )
    }
}

extension Color {
    static let pageBackground = Color(uiColor: .systemGroupedBackground)
    static let blockBackground = Color(uiColor: .secondarySystemGroupedBackground)
    /// Values the user has chosen: activity, workspace, minutes. On dark surfaces nearly as bright
    /// as titles, because the system's secondary grey is hard to read there at this size.
    static let chosenValue = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .label.withAlphaComponent(0.86) : .secondaryLabel
    })
}

extension Color {
    /// A time that had to give way. Dark enough to read on white, unlike the system's orange.
    static let movedTime = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 1, green: 0.77, blue: 0.49, alpha: 1) : UIColor(red: 0.6, green: 0.32, blue: 0, alpha: 1)
    })
}

// MARK: - Identity of blocks and tools

extension BlockKind {
    var title: String {
        switch self {
        case .productive: "Produktiv"
        case .sport: "Sport"
        }
    }

    var symbol: String {
        switch self {
        case .productive: "target"
        case .sport: "figure.run"
        }
    }

    var tint: Color {
        switch self {
        case .productive: .indigo
        case .sport: .green
        }
    }
}

extension PaletteTool {
    var title: String {
        switch self {
        case .productive: BlockKind.productive.title
        case .sport: BlockKind.sport.title
        case .anchor: "Anker"
        }
    }

    var symbol: String {
        switch self {
        case .productive: BlockKind.productive.symbol
        case .sport: BlockKind.sport.symbol
        case .anchor: Anchor.defaultSymbol
        }
    }

    var tint: Color {
        switch self {
        case .productive: BlockKind.productive.tint
        case .sport: BlockKind.sport.tint
        case .anchor: .orange
        }
    }
}

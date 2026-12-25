import CoreTransferable
import UniformTypeIdentifiers

extension UTType {
    /// Declared in Config/Info.plist.
    static let paletteTool = UTType(exportedAs: "com.leinadd26.personalos.palette-tool")
}

/// The elements that can be dragged from the tool palette into the timeline.
enum PaletteTool: String, Codable, CaseIterable, Identifiable, Sendable, Transferable {
    case productive
    case sport
    case anchor

    var id: String { rawValue }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .paletteTool)
    }

    /// Creates the item with sensible defaults, so that dropping never needs a configuration step.
    func makeItem() -> PlanItem {
        switch self {
        case .productive: .block(ActivityBlock(kind: .productive))
        case .sport: .block(ActivityBlock(kind: .sport))
        case .anchor: .anchor(Anchor(name: "Neuer Anker"))
        }
    }
}

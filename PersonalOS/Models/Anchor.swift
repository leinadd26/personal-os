import Foundation

/// Structures the day into phases. It has no duration, but it can say when the phase after it is meant to start.
struct Anchor: Identifiable, Codable, Hashable, Sendable {
    static let defaultSymbol = "flag"

    let id: UUID
    var name: String
    var symbol: String
    /// The start the user wishes for. Only the user changes it: a late day moves the forecast, never this.
    /// `nil` without a wish, also in everything stored earlier.
    var start: PhaseStart?

    init(id: UUID = UUID(), name: String, symbol: String = Anchor.defaultSymbol, start: PhaseStart? = nil) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.start = start
    }

    /// The motifs to choose from.
    static let symbols = [
        AnchorSymbol(id: "cup.and.saucer", name: "Tasse"),
        AnchorSymbol(id: "fork.knife", name: "Besteck"),
        AnchorSymbol(id: "sun.max", name: "Sonne"),
        AnchorSymbol(id: "moon", name: "Mond"),
        AnchorSymbol(id: "house", name: "Haus"),
        AnchorSymbol(id: defaultSymbol, name: "Flagge"),
    ]

    static func newDayDefaults() -> [Anchor] {
        [
            Anchor(name: "Frühstück", symbol: "cup.and.saucer"),
            Anchor(name: "Mittagessen", symbol: "fork.knife"),
            Anchor(name: "Abendessen", symbol: "moon"),
        ]
    }
}

struct AnchorSymbol: Identifiable, Hashable, Sendable {
    /// Name of the SF Symbol.
    let id: String
    let name: String
}

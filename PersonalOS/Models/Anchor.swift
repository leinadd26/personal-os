import Foundation

/// Structures the day into phases. Has neither a time nor a duration.
struct Anchor: Identifiable, Codable, Hashable, Sendable {
    static let defaultSymbol = "flag"

    let id: UUID
    var name: String
    var symbol: String

    init(id: UUID = UUID(), name: String, symbol: String = Anchor.defaultSymbol) {
        self.id = id
        self.name = name
        self.symbol = symbol
    }

    static func newDayDefaults() -> [Anchor] {
        [
            Anchor(name: "Frühstück", symbol: "cup.and.saucer"),
            Anchor(name: "Mittagessen", symbol: "fork.knife"),
            Anchor(name: "Abendessen", symbol: "moon"),
        ]
    }
}

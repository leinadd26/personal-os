import SwiftUI

/// Whether a row is being moved right now. Pauses hide meanwhile, because they belong to the
/// old order and would be left standing on their own.
@MainActor
@Observable
final class TimelineDragState {
    private(set) var isReordering = false

    func report(_ isReordering: Bool) {
        if self.isReordering != isReordering { self.isReordering = isReordering }
    }
}

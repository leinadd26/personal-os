import Foundation

// The seam between the app and wherever its data lives. Stores and views only know these protocols.
// Planning, carrying out and the library are kept apart, because they change on different devices.
//
// Everything is identified the same way on every device: days by their date ("2026-12-26"),
// blocks, anchors, runs and completions by UUID, library entries by their string ID.

/// What was planned, one entry per day.
protocol PlanStorage: Sendable {
    func load() -> [CalendarDay: DayEntry]
    func save(_ entry: DayEntry) throws
    func remove(_ day: CalendarDay) throws
}

/// What was carried out, one run per day.
protocol RunStorage: Sendable {
    func load(_ day: CalendarDay) -> DayRun?
    /// The latest day that was begun.
    func loadLatest() -> DayRun?
    func save(_ run: DayRun) throws

    /// The example belongs to this device only and never mixes with real days.
    func loadExample() -> DayRun?
    func removeExample()
}

/// Activities, workspaces and templates.
protocol LibraryStorage: Sendable {
    /// `nil` if nothing has been stored yet.
    func load() -> Library?
    func save(_ library: Library) throws
}

/// The one place that decides where data comes from.
struct AppStorages: Sendable {
    var plans: any PlanStorage
    var runs: any RunStorage
    var library: any LibraryStorage

    /// Files on this device.
    static let device = AppStorages(plans: PlanArchive.device, runs: RunArchive.device, library: LibraryArchive.device)
}

import Foundation

/// How far planning has come. Says nothing about whether the day was carried out.
enum PlanStatus: String, Codable, Sendable {
    case draft
    case planned
}

/// A day as it is stored.
struct DayEntry: Codable, Hashable, Sendable {
    var version = 1
    var status: PlanStatus
    var plan: DayPlan
    /// What was confirmed last, while a draft changes it again.
    var confirmed: DayPlan?

    /// The version other devices get. A draft alone has none.
    var confirmedPlan: DayPlan? { status == .planned ? plan : confirmed }
}

/// Keeps every planned day on the device, one file per day. So saving one day cannot touch
/// another, and a damaged file costs that day at most.
struct PlanArchive: PlanStorage {
    /// `nil` keeps nothing, for previews and tests.
    let folder: URL?

    static let device = PlanArchive(folder: URL.applicationSupportDirectory.appending(path: "Plans"))
    static let none = PlanArchive(folder: nil)

    func load() -> [CalendarDay: DayEntry] {
        guard let folder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [:] }

        var entries: [CalendarDay: DayEntry] = [:]
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file) else { continue }
            if let entry = try? JSONDecoder().decode(DayEntry.self, from: data) {
                entries[entry.plan.day] = entry
            } else {
                // Put aside instead of being overwritten by the next change.
                let aside = file.appendingPathExtension("damaged")
                try? FileManager.default.removeItem(at: aside)
                try? FileManager.default.moveItem(at: file, to: aside)
            }
        }
        return entries
    }

    func save(_ entry: DayEntry) throws {
        guard let folder else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(entry).write(to: file(for: entry.plan.day, in: folder), options: .atomic)
    }

    func remove(_ day: CalendarDay) throws {
        guard let folder else { return }
        let file = file(for: day, in: folder)
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        try FileManager.default.removeItem(at: file)
    }

    private func file(for day: CalendarDay, in folder: URL) -> URL {
        folder.appending(path: "\(day.id).json")
    }
}

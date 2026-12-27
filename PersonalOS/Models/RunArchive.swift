import Foundation

/// Keeps what was carried out on the device, one file per day, apart from the plans.
/// The example has a file of its own and never touches a real day.
struct RunArchive: RunStorage {
    /// `nil` keeps nothing, for previews and tests.
    let folder: URL?

    static let device = RunArchive(folder: URL.applicationSupportDirectory.appending(path: "Runs"))
    static let none = RunArchive(folder: nil)

    private static let exampleName = "example"

    func loadExample() -> DayRun? { load(Self.exampleName) }

    func loadAll() -> [DayRun] {
        guard let folder, let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return [] }
        return files.filter { $0.hasSuffix(".json") }.compactMap { CalendarDay(id: String($0.dropLast(5))) }.compactMap { load($0.id) }
    }

    /// Readable while the phone is locked, because steps are also taken on the lock screen.
    func save(_ run: DayRun) throws {
        guard let folder else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(run).write(to: file(run.isExample ? Self.exampleName : run.day.id, in: folder), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func removeExample() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: file(Self.exampleName, in: folder))
    }

    private func load(_ name: String) -> DayRun? {
        guard let folder else { return nil }
        let file = file(name, in: folder)
        guard FileManager.default.fileExists(atPath: file.path), let data = try? Data(contentsOf: file) else { return nil }
        if let run = try? JSONDecoder().decode(DayRun.self, from: data) { return run }
        // Put aside instead of being overwritten by the next step.
        try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("damaged-\(UUID().uuidString)"))
        return nil
    }

    private func file(_ name: String, in folder: URL) -> URL {
        folder.appending(path: "\(name).json")
    }
}

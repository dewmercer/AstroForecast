import Foundation
import OSLog

/// Copies the saved places and every setting from the app's own container into the App Group, once.
///
/// It only copies: the old file and keys stay, so a downgrade to a version without the App Group
/// still finds them. Nothing already in the group is overwritten, so a run interrupted part-way
/// resumes safely. The flag is set only after everything is copied; a failed copy is retried on the
/// next launch. The forecast cache is not copied, as it is refetched.
struct SharedStorageMigration {
    static let flagKey = "migratedToAppGroup"
    static let placesFileName = "places.json"
    /// Where an in-progress copy of `places.json` is written before it is moved into place.
    static let temporaryPlacesFileName = "places.json.migrating"

    private let oldDefaults: UserDefaults
    private let newDefaults: UserDefaults
    private let oldSupport: URL
    private let newSupport: URL
    private let fileManager: FileManager

    init(
        oldDefaults: UserDefaults, newDefaults: UserDefaults, oldSupport: URL, newSupport: URL,
        fileManager: FileManager = .default
    ) {
        self.oldDefaults = oldDefaults
        self.newDefaults = newDefaults
        self.oldSupport = oldSupport
        self.newSupport = newSupport
        self.fileManager = fileManager
    }

    /// True once a run has copied everything.
    var hasRun: Bool { newDefaults.bool(forKey: Self.flagKey) }

    func runIfNeeded() {
        guard !hasRun else { return }
        do {
            try copyPlaces()
        } catch {
            Logger(subsystem: "org.davemercer.astroforecast", category: "SharedStorageMigration")
                .error("Could not copy places: \(error.localizedDescription, privacy: .public)")
            return
        }
        for key in AppSettings.Key.all where newDefaults.object(forKey: key) == nil {
            if let value = oldDefaults.object(forKey: key) { newDefaults.set(value, forKey: key) }
        }
        newDefaults.set(true, forKey: Self.flagKey)
    }

    /// Copies `places.json` unless the group already has one. The copy goes to a temporary name first
    /// and is then moved into place, so an interrupted copy never leaves a partial `places.json`
    /// that would block the next attempt.
    private func copyPlaces() throws {
        let source = oldSupport.appendingPathComponent(Self.placesFileName)
        let destination = newSupport.appendingPathComponent(Self.placesFileName)
        guard fileManager.fileExists(atPath: source.path), !fileManager.fileExists(atPath: destination.path) else {
            return
        }
        try fileManager.createDirectory(at: newSupport, withIntermediateDirectories: true)
        let temporary = newSupport.appendingPathComponent(Self.temporaryPlacesFileName)
        if fileManager.fileExists(atPath: temporary.path) { try fileManager.removeItem(at: temporary) }
        try fileManager.copyItem(at: source, to: temporary)
        // Fails rather than overwrites if `places.json` appeared meanwhile.
        try fileManager.moveItem(at: temporary, to: destination)
    }
}

import Foundation
import Testing
@testable import AstroForecast

/// The one-time copy of places and settings from the app's own container into the App Group.
struct SharedStorageMigrationTests {
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("MigrationTests-\(UUID().uuidString)", isDirectory: true)
    private let oldDefaults = UserDefaults(suiteName: "MigrationTests-old-\(UUID().uuidString)")!
    private let newDefaults = UserDefaults(suiteName: "MigrationTests-new-\(UUID().uuidString)")!

    private var oldSupport: URL { root.appendingPathComponent("old/Application Support", isDirectory: true) }
    private var newSupport: URL { root.appendingPathComponent("group/Library/Application Support", isDirectory: true) }
    private var oldPlaces: URL { oldSupport.appendingPathComponent("places.json") }
    private var newPlaces: URL { newSupport.appendingPathComponent("places.json") }

    private var migration: SharedStorageMigration {
        SharedStorageMigration(
            oldDefaults: oldDefaults, newDefaults: newDefaults, oldSupport: oldSupport, newSupport: newSupport
        )
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func read(_ url: URL) throws -> String {
        try String(decoding: Data(contentsOf: url), as: UTF8.self)
    }

    @Test func migratesPlacesAndSettingsOnce() throws {
        try write(#"{"saved":[]}"#, to: oldPlaces)
        oldDefaults.set("kn", forKey: "speedUnit")

        migration.runIfNeeded()

        #expect(try read(newPlaces) == #"{"saved":[]}"#)
        #expect(newDefaults.string(forKey: "speedUnit") == "kn")
        #expect(newDefaults.bool(forKey: "migratedToAppGroup"))
        #expect(migration.hasRun)

        // A second run copies nothing, and the old data stays in place for a downgrade.
        try write(#"{"saved":[],"changed":true}"#, to: oldPlaces)
        oldDefaults.set("mph", forKey: "speedUnit")
        migration.runIfNeeded()
        #expect(try read(newPlaces) == #"{"saved":[]}"#)
        #expect(newDefaults.string(forKey: "speedUnit") == "kn")
        #expect(FileManager.default.fileExists(atPath: oldPlaces.path))
    }

    @Test func copiesEveryAppSettingsKey() throws {
        for key in AppSettings.Key.all { oldDefaults.set("value-\(key)", forKey: key) }
        migration.runIfNeeded()
        for key in AppSettings.Key.all {
            #expect(newDefaults.string(forKey: key) == "value-\(key)", "\(key)")
            #expect(oldDefaults.string(forKey: key) == "value-\(key)", "\(key) stays in the old store")
        }
    }

    @Test func neverOverwritesNewData() throws {
        try write("old", to: oldPlaces)
        try write("new", to: newPlaces)
        oldDefaults.set("kn", forKey: "speedUnit")
        newDefaults.set("mph", forKey: "speedUnit")

        migration.runIfNeeded()

        #expect(newDefaults.string(forKey: "speedUnit") == "mph")
        #expect(try read(newPlaces) == "new")
        #expect(newDefaults.bool(forKey: "migratedToAppGroup"))
    }

    @Test func resumesAfterPartialRun() throws {
        try write("places", to: oldPlaces)
        try write("places", to: newPlaces)
        oldDefaults.set("kn", forKey: "speedUnit")
        oldDefaults.set("utc", forKey: "timeDisplay")

        migration.runIfNeeded()

        #expect(try read(newPlaces) == "places")
        #expect(newDefaults.string(forKey: "speedUnit") == "kn")
        #expect(newDefaults.string(forKey: "timeDisplay") == "utc")
        #expect(newDefaults.bool(forKey: "migratedToAppGroup"))
    }

    @Test func freshInstallHasNothingToCopy() throws {
        migration.runIfNeeded()
        #expect(!FileManager.default.fileExists(atPath: newPlaces.path))
        #expect(newDefaults.bool(forKey: "migratedToAppGroup"))
    }

    /// A failed file copy leaves the flag unset, so the next launch tries again.
    @Test func failedCopyIsRetried() throws {
        try write("places", to: oldPlaces)
        // A file where the group's Application Support folder should be makes the copy fail.
        try write("blocker", to: newSupport)

        migration.runIfNeeded()
        #expect(!migration.hasRun)

        try FileManager.default.removeItem(at: newSupport)
        migration.runIfNeeded()
        #expect(migration.hasRun)
        #expect(try read(newPlaces) == "places")
    }
}

// AstroForecastTests/SharedStorageMigrationTests.swift
//
// Purpose:
//   Tests for the one-time copy of places and settings into the App Group.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecast

/// The one-time copy of places and settings from the app's own container into the App Group.
final class SharedStorageMigrationTests {
    /// A unique temp directory.
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("MigrationTests-\(UUID().uuidString)", isDirectory: true)
    /// The app's own defaults suite name.
    private let oldSuite = "MigrationTests-old-\(UUID().uuidString)"
    /// The group's defaults suite name.
    private let newSuite = "MigrationTests-new-\(UUID().uuidString)"
    /// The app's own defaults.
    private let oldDefaults: UserDefaults
    /// The group's defaults.
    private let newDefaults: UserDefaults

    /// Opens both suites.
    init() {
        oldDefaults = UserDefaults(suiteName: oldSuite)!
        newDefaults = UserDefaults(suiteName: newSuite)!
    }

    /// Removes the directory and both suites.
    deinit {
        try? FileManager.default.removeItem(at: root)
        oldDefaults.removePersistentDomain(forName: oldSuite)
        newDefaults.removePersistentDomain(forName: newSuite)
    }

    /// The app's own Application Support.
    private var oldSupport: URL { root.appendingPathComponent("old/Application Support", isDirectory: true) }
    /// The group's Application Support.
    private var newSupport: URL { root.appendingPathComponent("group/Library/Application Support", isDirectory: true) }
    /// The app's own places file.
    private var oldPlaces: URL { oldSupport.appendingPathComponent("places.json") }
    /// The group's places file.
    private var newPlaces: URL { newSupport.appendingPathComponent("places.json") }

    /// The migration between the two.
    private var migration: SharedStorageMigration {
        SharedStorageMigration(
            oldDefaults: oldDefaults, newDefaults: newDefaults, oldSupport: oldSupport, newSupport: newSupport
        )
    }

    /// Writes a file, creating its folder.
    /// - Parameters:
    ///   - text: The contents.
    ///   - url: The file.
    /// - Throws: A file-system error.
    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    /// - Parameter url: The file.
    /// - Returns: Its contents.
    /// - Throws: A file-system error when it can't be read.
    private func read(_ url: URL) throws -> String {
        try String(decoding: Data(contentsOf: url), as: UTF8.self)
    }

    /// Test: Migrates places and settings once.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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

    /// Test: Copies every app settings key.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func copiesEveryAppSettingsKey() throws {
        for key in AppSettings.Key.all { oldDefaults.set("value-\(key)", forKey: key) }
        migration.runIfNeeded()
        for key in AppSettings.Key.all {
            #expect(newDefaults.string(forKey: key) == "value-\(key)", "\(key)")
            #expect(oldDefaults.string(forKey: key) == "value-\(key)", "\(key) stays in the old store")
        }
    }

    /// Test: Never overwrites new data.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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

    /// Test: Resumes after partial run.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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

    /// Test: Fresh install has nothing to copy.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func freshInstallHasNothingToCopy() throws {
        migration.runIfNeeded()
        #expect(!FileManager.default.fileExists(atPath: newPlaces.path))
        #expect(newDefaults.bool(forKey: "migratedToAppGroup"))
    }

    /// A failed file copy leaves the flag unset, so the next launch tries again.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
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

    /// A partial copy left by an interrupted run never blocks the next one, and is replaced by the full file.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func leftoverPartialCopyDoesNotBlock() throws {
        try write("places", to: oldPlaces)
        try write("partial", to: newSupport.appendingPathComponent("places.json.migrating"))

        migration.runIfNeeded()

        #expect(migration.hasRun)
        #expect(try read(newPlaces) == "places")
        #expect(!FileManager.default.fileExists(atPath: newSupport.appendingPathComponent("places.json.migrating").path))
    }
}

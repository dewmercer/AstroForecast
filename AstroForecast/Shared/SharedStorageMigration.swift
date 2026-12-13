// AstroForecast/Shared/SharedStorageMigration.swift
//
// Purpose:
//   The one-time, copy-only migration of places and settings from the app's own container into the App
//   Group shared with the widgets.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import OSLog

/// Copies the saved places and every setting from the app's own container into the App Group, once.
///
/// It only copies: the old file and keys stay, so a downgrade to a version without the App Group
/// still finds them. Nothing already in the group is overwritten, so a run interrupted part-way
/// resumes safely. The flag is set only after everything is copied; a failed copy is retried on the
/// next launch. The forecast cache is not copied, as it is refetched.
struct SharedStorageMigration {
    /// The group defaults key set once the migration has run.
    static let flagKey = "migratedToAppGroup"
    /// The places file's name.
    static let placesFileName = "places.json"
    /// Where an in-progress copy of `places.json` is written before it is moved into place.
    static let temporaryPlacesFileName = "places.json.migrating"

    /// The app's own defaults (the source).
    private let oldDefaults: UserDefaults
    /// The group's defaults (the destination).
    private let newDefaults: UserDefaults
    /// The app's own Application Support folder.
    private let oldSupport: URL
    /// The group's Application Support folder.
    private let newSupport: URL
    /// The file manager.
    private let fileManager: FileManager

    /// Creates the migration.
    /// - Parameters:
    ///   - oldDefaults: The app's own defaults.
    ///   - newDefaults: The group's defaults.
    ///   - oldSupport: The app's Application Support folder.
    ///   - newSupport: The group's Application Support folder.
    ///   - fileManager: The file manager; the default one by default.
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

    /// Copies the places file and every setting not yet in the group, then sets the flag. A failed places copy is
    /// logged and leaves the flag unset, so it is retried on the next launch.
    func runIfNeeded() {
        guard !hasRun else { return }
        do {
            try copyPlaces()
        } catch {
            Logger(subsystem: "org.davemercer.astroforecast", category: "SharedStorageMigration")
                .error("Could not copy places: \(error.localizedDescription, privacy: .public)")
            return
        }
        for key in SettingsKey.all where newDefaults.object(forKey: key) == nil {
            if let value = oldDefaults.object(forKey: key) { newDefaults.set(value, forKey: key) }
        }
        newDefaults.set(true, forKey: Self.flagKey)
    }

    /// Copies `places.json` unless the group already has one. The copy goes to a temporary name first
    /// and is then moved into place, so an interrupted copy never leaves a partial `places.json`
    /// that would block the next attempt.
    /// - Throws: A file-system error when the folder can't be created or the file can't be copied or moved.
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

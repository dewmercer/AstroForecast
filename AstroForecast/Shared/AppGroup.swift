// AstroForecast/Shared/AppGroup.swift
//
// Purpose:
//   The App Group shared by the app and its widgets: its identifier per platform, container, defaults
//   and the folders for places and the forecast cache.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation

/// The App Group the app shares with its widgets: places, settings and the forecast cache live here.
enum AppGroup {
    /// iOS uses the classic `group.` form. macOS uses the team-prefixed form, which avoids the
    /// cross-app data prompt that macOS 15 shows for `group.` containers.
    static var identifier: String {
        #if os(macOS)
        "439DFSB44F.org.davemercer.astroforecast"
        #else
        "group.org.davemercer.astroforecast"
        #endif
    }

    /// The group's shared container, or nil when the build lacks the entitlement (e.g. an unsigned test host).
    /// - Parameter fileManager: The file manager; the default one by default.
    /// - Returns: The container's URL, or nil.
    static func containerURL(fileManager: FileManager = .default) -> URL? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    /// The group's shared user defaults.
    /// - Returns: The defaults, or nil when the suite can't be opened.
    static func defaults() -> UserDefaults? {
        UserDefaults(suiteName: identifier)
    }

    /// `<container>/Library/Application Support`, where `places.json` lives.
    /// - Parameter container: The group container.
    /// - Returns: The folder's URL.
    static func supportDirectory(in container: URL) -> URL {
        container.appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
    }

    /// `<container>/Library/Caches`. The forecast cache is its `forecasts` folder.
    /// - Parameter container: The group container.
    /// - Returns: The folder's URL.
    static func cachesDirectory(in container: URL) -> URL {
        container.appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Caches", isDirectory: true)
    }

    /// The forecast cache's folder inside a caches directory.
    /// - Parameter caches: A caches directory.
    /// - Returns: Its `forecasts` folder.
    static func forecastCacheDirectory(in caches: URL) -> URL {
        caches.appendingPathComponent("forecasts", isDirectory: true)
    }
}

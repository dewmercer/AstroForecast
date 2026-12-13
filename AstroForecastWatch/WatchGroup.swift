// AstroForecastWatch/WatchGroup.swift
//
// Purpose:
//   The watch App Group shared by the watch app and its complications: the iPhone's last snapshot and
//   the forecast cache.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation

/// The watch App Group, shared by the watch app and its complications: the iPhone's last snapshot and the
/// forecast cache. Separate from the iPhone's group, which the watch cannot read.
enum WatchGroup {
    /// The group's identifier.
    static let identifier = "group.org.davemercer.astroforecast.watch"
    /// The snapshot file's name.
    static let snapshotFileName = "snapshot.json"

    /// The group's container, or nil when the build lacks the entitlement.
    /// - Parameter fileManager: The file manager; the default one by default.
    /// - Returns: The container's URL, or nil.
    static func containerURL(fileManager: FileManager = .default) -> URL? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    /// `<container>/Library/Application Support/snapshot.json`.
    /// - Parameter container: The group container.
    /// - Returns: The snapshot file's URL.
    static func snapshotURL(in container: URL) -> URL {
        container.appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(snapshotFileName)
    }

    /// `<container>/Library/Caches/forecasts`, the forecast cache's folder.
    /// - Parameter container: The group container.
    /// - Returns: The folder's URL.
    static func forecastCacheDirectory(in container: URL) -> URL {
        container.appendingPathComponent("Library/Caches/forecasts", isDirectory: true)
    }

    /// The snapshot saved in the group, as the complications read it.
    /// - Returns: The snapshot, or nil.
    static func savedSnapshot() -> WatchSnapshot? {
        containerURL().map(snapshotURL(in:)).flatMap(readSnapshot(from:))
    }

    /// A saved snapshot, or nil when there is none or it comes from a newer version.
    /// - Parameter url: The snapshot file.
    /// - Returns: The snapshot, or nil.
    static func readSnapshot(from url: URL) -> WatchSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(WatchSnapshot.self, from: data),
              snapshot.version <= WatchSnapshot.currentVersion else { return nil }
        return snapshot
    }
}

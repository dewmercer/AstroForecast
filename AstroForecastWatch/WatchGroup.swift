import AstroForecastKit
import Foundation

/// The watch App Group, shared by the watch app and its complications: the iPhone's last snapshot and the
/// forecast cache. Separate from the iPhone's group, which the watch cannot read.
enum WatchGroup {
    static let identifier = "group.org.davemercer.astroforecast.watch"
    static let snapshotFileName = "snapshot.json"

    /// The group's container, or nil when the build lacks the entitlement.
    static func containerURL(fileManager: FileManager = .default) -> URL? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    /// `<container>/Library/Application Support/snapshot.json`.
    static func snapshotURL(in container: URL) -> URL {
        container.appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent(snapshotFileName)
    }

    /// `<container>/Library/Caches/forecasts`, the forecast cache's folder.
    static func forecastCacheDirectory(in container: URL) -> URL {
        container.appendingPathComponent("Library/Caches/forecasts", isDirectory: true)
    }

    /// The snapshot saved in the group, as the complications read it.
    static func savedSnapshot() -> WatchSnapshot? {
        containerURL().map(snapshotURL(in:)).flatMap(readSnapshot(from:))
    }

    /// A saved snapshot, or nil when there is none or it comes from a newer version.
    static func readSnapshot(from url: URL) -> WatchSnapshot? {
        guard let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(WatchSnapshot.self, from: data),
              snapshot.version <= WatchSnapshot.currentVersion else { return nil }
        return snapshot
    }
}

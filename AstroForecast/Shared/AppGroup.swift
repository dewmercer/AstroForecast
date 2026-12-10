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
    static func containerURL(fileManager: FileManager = .default) -> URL? {
        fileManager.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    /// The group's shared user defaults.
    static func defaults() -> UserDefaults? {
        UserDefaults(suiteName: identifier)
    }
}

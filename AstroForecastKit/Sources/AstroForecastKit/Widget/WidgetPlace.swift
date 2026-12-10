import Foundation

/// Which place a widget shows.
public enum WidgetPlaceChoice: Hashable, Sendable {
    case sameAsApp
    case currentLocation
    case saved(UUID)
}

public enum WidgetPlace {
    /// Resolves a widget's place choice. `nil` only when there are no places at all.
    public static func resolve(_ choice: WidgetPlaceChoice, current: Place?, saved: [Place],
                               appSelected: UUID?) -> Place? {
        switch choice {
        case .sameAsApp:
            return sameAsApp(current: current, saved: saved, appSelected: appSelected)
        case .currentLocation:
            return current ?? saved.first
        case .saved(let id):
            return saved.first { $0.id == id }
                ?? sameAsApp(current: current, saved: saved, appSelected: appSelected)
        }
    }

    private static func sameAsApp(current: Place?, saved: [Place], appSelected: UUID?) -> Place? {
        if let appSelected {
            if let current, current.id == appSelected { return current }
            if let place = saved.first(where: { $0.id == appSelected }) { return place }
        }
        return current ?? saved.first
    }
}

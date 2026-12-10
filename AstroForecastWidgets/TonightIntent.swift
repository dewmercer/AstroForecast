import AppIntents
import AstroForecastKit
import Foundation

/// A Tonight widget's settings: which place, and which score the circular widget shows.
struct TonightIntent: WidgetConfigurationIntent {
    static let title = LocalizedStringResource("Tonight", comment: "Widget title: tonight's observing conditions")

    @Parameter(title: LocalizedStringResource("Place", comment: "Widget setting: which place it shows"))
    var place: PlaceEntity?

    @Parameter(
        title: LocalizedStringResource("Score", comment: "Widget setting: which score it shows"),
        default: .both
    )
    var score: ScoreChoice

    #if os(macOS)
    /// The Mac has no Lock Screen widgets, so the score setting would do nothing there: show only the place.
    static var parameterSummary: some ParameterSummary {
        Summary {
            \.$place
        }
    }
    #endif

    /// nil (never chosen) follows the app.
    var placeChoice: WidgetPlaceChoice { place?.choice ?? .sameAsApp }
}

/// Which score the circular widget shows. "Both" shows the better of the two.
enum ScoreChoice: String, AppEnum {
    case both, planetary, deepSky

    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("Score", comment: "Widget setting: which score it shows")
    )
    static let caseDisplayRepresentations: [ScoreChoice: DisplayRepresentation] = [
        .both: DisplayRepresentation(title: LocalizedStringResource("Both", comment: "Widget setting: show the better of the two scores")),
        .planetary: DisplayRepresentation(title: LocalizedStringResource("Planetary", comment: "Score for planets, Moon and double stars")),
        .deepSky: DisplayRepresentation(title: LocalizedStringResource("Deep sky", comment: "Score for galaxies, nebulae and clusters")),
    ]
}

/// A place a widget can show: "Same as app", "Current location" or one of the saved places.
struct PlaceEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("Place", comment: "Widget setting: which place it shows")
    )
    static let defaultQuery = PlaceQuery()

    private static let sameAsAppID = "sameAsApp"
    private static let currentLocationID = "currentLocation"

    let id: String
    private let title: LocalizedStringResource

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: title) }

    var choice: WidgetPlaceChoice {
        switch id {
        case Self.sameAsAppID: .sameAsApp
        case Self.currentLocationID: .currentLocation
        default: UUID(uuidString: id).map(WidgetPlaceChoice.saved) ?? .sameAsApp
        }
    }

    static let sameAsApp = PlaceEntity(
        id: sameAsAppID, title: LocalizedStringResource("Same as app", comment: "Widget setting: show the place selected in the app")
    )
    static let currentLocation = PlaceEntity(
        id: currentLocationID,
        title: LocalizedStringResource("Current location", comment: "Widget setting: the last known location")
    )

    init(saved place: Place) {
        id = place.id.uuidString
        title = "\(place.name)"
    }

    private init(id: String, title: LocalizedStringResource) {
        self.id = id
        self.title = title
    }
}

/// The choices, with the saved places read from the App Group (read-only).
struct PlaceQuery: EntityQuery {
    func entities(for identifiers: [PlaceEntity.ID]) async throws -> [PlaceEntity] {
        allEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [PlaceEntity] {
        allEntities()
    }

    func defaultResult() async -> PlaceEntity? {
        .sameAsApp
    }

    private func allEntities() -> [PlaceEntity] {
        let saved = WidgetStorage.places()?.saved ?? []
        return [.sameAsApp, .currentLocation] + saved.map(PlaceEntity.init(saved:))
    }
}

import AppIntents
import AstroForecastKit
import Foundation

/// A complication's setting: which place it shows. Watch faces offer the `recommendations()` of the
/// provider: "Same as app", then each saved place the iPhone sent.
struct ComplicationIntent: WidgetConfigurationIntent {
    static let title = LocalizedStringResource("Tonight", comment: "Widget title: tonight's observing conditions")

    @Parameter(title: LocalizedStringResource("Place", comment: "Widget setting: which place it shows"))
    var place: ComplicationPlaceEntity?

    init() {}

    init(place: ComplicationPlaceEntity) {
        self.place = place
    }

    /// nil (never chosen) follows the app.
    var placeChoice: WidgetPlaceChoice { place?.choice ?? .sameAsApp }
}

/// A place a complication can show: "Same as app" or one of the saved places in the watch's snapshot.
struct ComplicationPlaceEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("Place", comment: "Widget setting: which place it shows")
    )
    static let defaultQuery = ComplicationPlaceQuery()

    private static let sameAsAppID = "sameAsApp"

    let id: String
    private let title: LocalizedStringResource

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: title) }

    var choice: WidgetPlaceChoice {
        UUID(uuidString: id).map(WidgetPlaceChoice.saved) ?? .sameAsApp
    }

    static let sameAsApp = ComplicationPlaceEntity(
        id: sameAsAppID, title: LocalizedStringResource("Same as app", comment: "Widget setting: show the place selected in the app")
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

/// The choices, with the saved places read from the watch App Group's snapshot.
struct ComplicationPlaceQuery: EntityQuery {
    func entities(for identifiers: [ComplicationPlaceEntity.ID]) async throws -> [ComplicationPlaceEntity] {
        Self.all().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ComplicationPlaceEntity] {
        Self.all()
    }

    func defaultResult() async -> ComplicationPlaceEntity? {
        .sameAsApp
    }

    static func all(snapshot: WatchSnapshot? = WatchGroup.savedSnapshot()) -> [ComplicationPlaceEntity] {
        [.sameAsApp] + (snapshot?.saved ?? []).map(ComplicationPlaceEntity.init(saved:))
    }
}

// AstroForecastWidgets/TonightIntent.swift
//
// Purpose:
//   The Tonight widget's configuration: which place (same as app, current location or a saved place)
//   and which score the circular widget shows.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AppIntents
import AstroForecastKit
import Foundation

/// A Tonight widget's settings: which place, and which score the circular widget shows.
struct TonightIntent: WidgetConfigurationIntent {
    /// The configuration's title.
    static let title = LocalizedStringResource("Tonight", comment: "Widget title: tonight's observing conditions")

    @Parameter(title: LocalizedStringResource("Place", comment: "Widget setting: which place it shows"))
    /// The place chosen, or nil before one is.
    var place: PlaceEntity?

    @Parameter(
        title: LocalizedStringResource("Score", comment: "Widget setting: which score it shows"),
        default: .both
    )
    /// The score the circular widget shows.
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
    /// The better of the two; planetary; deep sky.
    case both, planetary, deepSky

    /// The setting's name.
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("Score", comment: "Widget setting: which score it shows")
    )
    /// Each choice's name.
    static let caseDisplayRepresentations: [ScoreChoice: DisplayRepresentation] = [
        .both: DisplayRepresentation(title: LocalizedStringResource("Both", comment: "Widget setting: show the better of the two scores")),
        .planetary: DisplayRepresentation(title: LocalizedStringResource("Planetary", comment: "Score for planets, Moon and double stars")),
        .deepSky: DisplayRepresentation(title: LocalizedStringResource("Deep sky", comment: "Score for galaxies, nebulae and clusters")),
    ]
}

/// A place a widget can show: "Same as app", "Current location" or one of the saved places.
struct PlaceEntity: AppEntity {
    /// The setting's name.
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("Place", comment: "Widget setting: which place it shows")
    )
    /// The query listing the choices.
    static let defaultQuery = PlaceQuery()

    /// The id of "Same as app".
    private static let sameAsAppID = "sameAsApp"
    /// The id of "Current location".
    private static let currentLocationID = "currentLocation"

    /// The choice's id: a fixed id, or a saved place's UUID.
    let id: String
    /// The choice's name.
    private let title: LocalizedStringResource

    /// How the choice is shown.
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: title) }

    /// The choice as the Kit's place choice; an unknown id follows the app.
    var choice: WidgetPlaceChoice {
        switch id {
        case Self.sameAsAppID: .sameAsApp
        case Self.currentLocationID: .currentLocation
        default: UUID(uuidString: id).map(WidgetPlaceChoice.saved) ?? .sameAsApp
        }
    }

    /// "Same as app".
    static let sameAsApp = PlaceEntity(
        id: sameAsAppID, title: LocalizedStringResource("Same as app", comment: "Widget setting: show the place selected in the app")
    )
    /// "Current location".
    static let currentLocation = PlaceEntity(
        id: currentLocationID,
        title: LocalizedStringResource("Current location", comment: "Widget setting: the last known location")
    )

    /// A saved place's choice.
    /// - Parameter place: The place.
    init(saved place: Place) {
        id = place.id.uuidString
        title = "\(place.name)"
    }

    /// - Parameters:
    ///   - id: The choice's id.
    ///   - title: Its name.
    private init(id: String, title: LocalizedStringResource) {
        self.id = id
        self.title = title
    }
}

/// The choices, with the saved places read from the App Group (read-only).
struct PlaceQuery: EntityQuery {
    /// - Parameter identifiers: The ids asked for.
    /// - Returns: The choices with those ids.
    /// - Throws: Never; the signature is the protocol's.
    func entities(for identifiers: [PlaceEntity.ID]) async throws -> [PlaceEntity] {
        allEntities().filter { identifiers.contains($0.id) }
    }

    /// - Returns: Every choice.
    /// - Throws: Never; the signature is the protocol's.
    func suggestedEntities() async throws -> [PlaceEntity] {
        allEntities()
    }

    /// - Returns: "Same as app".
    func defaultResult() async -> PlaceEntity? {
        .sameAsApp
    }

    /// - Returns: Same as app, current location, then the saved places.
    private func allEntities() -> [PlaceEntity] {
        let saved = WidgetStorage.places()?.saved ?? []
        return [.sameAsApp, .currentLocation] + saved.map(PlaceEntity.init(saved:))
    }
}

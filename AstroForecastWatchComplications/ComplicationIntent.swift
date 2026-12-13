// AstroForecastWatchComplications/ComplicationIntent.swift
//
// Purpose:
//   A complication's configuration (which place it shows) and the place choices read from the watch's
//   snapshot.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AppIntents
import AstroForecastKit
import Foundation

/// A complication's setting: which place it shows. Watch faces offer the `recommendations()` of the
/// provider: "Same as app", then each saved place the iPhone sent.
struct ComplicationIntent: WidgetConfigurationIntent {
    /// The configuration's title.
    static let title = LocalizedStringResource("Tonight", comment: "Widget title: tonight's observing conditions")

    @Parameter(title: LocalizedStringResource("Place", comment: "Widget setting: which place it shows"))
    /// The place chosen, or nil before one is.
    var place: ComplicationPlaceEntity?

    /// A configuration with no place chosen (follows the app).
    init() {}

    /// - Parameter place: The place chosen.
    init(place: ComplicationPlaceEntity) {
        self.place = place
    }

    /// nil (never chosen) follows the app.
    var placeChoice: WidgetPlaceChoice { place?.choice ?? .sameAsApp }
}

/// A place a complication can show: "Same as app" or one of the saved places in the watch's snapshot.
struct ComplicationPlaceEntity: AppEntity {
    /// The setting's name.
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("Place", comment: "Widget setting: which place it shows")
    )
    /// The query listing the choices.
    static let defaultQuery = ComplicationPlaceQuery()

    /// The id of "Same as app".
    private static let sameAsAppID = "sameAsApp"

    /// The choice's id: "sameAsApp" or a saved place's UUID.
    let id: String
    /// The choice's name.
    private let title: LocalizedStringResource

    /// How the choice is shown.
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: title) }

    /// The choice as the Kit's place choice; anything but a UUID follows the app.
    var choice: WidgetPlaceChoice {
        UUID(uuidString: id).map(WidgetPlaceChoice.saved) ?? .sameAsApp
    }

    /// "Same as app".
    static let sameAsApp = ComplicationPlaceEntity(
        id: sameAsAppID, title: LocalizedStringResource("Same as app", comment: "Widget setting: show the place selected in the app")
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

/// The choices, with the saved places read from the watch App Group's snapshot.
struct ComplicationPlaceQuery: EntityQuery {
    /// - Parameter identifiers: The ids asked for.
    /// - Returns: The choices with those ids.
    /// - Throws: Never; the signature is the protocol's.
    func entities(for identifiers: [ComplicationPlaceEntity.ID]) async throws -> [ComplicationPlaceEntity] {
        Self.all().filter { identifiers.contains($0.id) }
    }

    /// - Returns: Every choice.
    /// - Throws: Never; the signature is the protocol's.
    func suggestedEntities() async throws -> [ComplicationPlaceEntity] {
        Self.all()
    }

    /// - Returns: "Same as app".
    func defaultResult() async -> ComplicationPlaceEntity? {
        .sameAsApp
    }

    /// - Parameter snapshot: The phone's snapshot; the saved one by default.
    /// - Returns: "Same as app", then each saved place.
    static func all(snapshot: WatchSnapshot? = WatchGroup.savedSnapshot()) -> [ComplicationPlaceEntity] {
        [.sameAsApp] + (snapshot?.saved ?? []).map(ComplicationPlaceEntity.init(saved:))
    }
}

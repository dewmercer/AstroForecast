// AstroForecast/Places/AddPlaceView.swift
//
// Purpose:
//   The add-place screen and its view model: typed coordinates are used directly, anything else is a
//   debounced name search; picking a result saves (or selects) the place.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Observation
import SwiftUI

/// Drives the add-place screen: a typed coordinate is used directly, anything else is a name search.
@MainActor @Observable
final class AddPlaceViewModel {
    /// The text typed.
    var query = ""
    /// The search results.
    private(set) var results: [GeocodingResult] = []
    /// The coordinate typed, when the text parses as one.
    private(set) var parsedCoordinate: Coordinate?
    /// True when the text is only numbers and coordinate punctuation, isn't a valid coordinate, and
    /// the name search answered with nothing for it either. A failed search sets `searchFailed` instead.
    private(set) var coordinatesOutOfRange = false
    /// True while a search is running.
    private(set) var isSearching = false
    /// True when the last search failed (offline or a bad response).
    private(set) var searchFailed = false

    /// The search client.
    @ObservationIgnored private let client: OpenMeteoClient
    /// How long typing must pause before a search.
    @ObservationIgnored private let debounce: Duration
    /// The language for result names.
    @ObservationIgnored private let languageCode: String

    /// The shortest text searched, in characters.
    private static let minimumQueryLength = 2

    /// - Parameters:
    ///   - client: The search client.
    ///   - debounce: The typing pause; 300 ms by default.
    ///   - languageCode: The language for result names; the device's by default.
    init(
        client: OpenMeteoClient, debounce: Duration = .milliseconds(300),
        languageCode: String = Locale.current.language.languageCode?.identifier ?? "en"
    ) {
        self.client = client
        self.debounce = debounce
        self.languageCode = languageCode
    }

    /// Call when `query` changes, from a task that is cancelled when it changes again. Waits for the
    /// debounce, then parses or searches. Coordinate-like text that doesn't parse (a postcode such as
    /// "SE1 4EE") is searched too, and is reported out of range only if the search finds nothing.
    /// A result for a query that is no longer current is dropped.
    func update() async {
        let current = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searchFailed = false
        coordinatesOutOfRange = false
        parsedCoordinate = CoordinateParser.parse(current)
        guard parsedCoordinate == nil, current.count >= Self.minimumQueryLength else {
            results = []
            isSearching = false
            return
        }
        let mayBeCoordinates = Self.looksLikeCoordinates(current)

        // Earlier results stay visible until the new ones arrive.
        isSearching = true
        do {
            try await Task.sleep(for: debounce)
            let found = try await client.search(current, languageCode: languageCode)
            guard !Task.isCancelled, isCurrent(current) else { return }
            results = found
            coordinatesOutOfRange = mayBeCoordinates && found.isEmpty
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, isCurrent(current) else { return }
            results = []
            // The search never answered, so even coordinate-like text may be a name: report the failure.
            searchFailed = true
        }
        isSearching = false
    }

    /// The characters coordinate text may contain.
    private static let coordinateCharacters = CharacterSet(charactersIn: "0123456789.,;:+-°'\"′″NSEWnsew")
        .union(.whitespaces)

    /// Coordinate-like means only coordinate characters and at least two numbers, so a lone
    /// number such as a postal code ("75001") is still searched by name.
    /// - Parameter text: The text typed.
    /// - Returns: True when it looks like coordinates.
    private static func looksLikeCoordinates(_ text: String) -> Bool {
        guard text.unicodeScalars.allSatisfy(coordinateCharacters.contains) else { return false }
        return text.matches(of: /\d+(?:[.,]\d+)?/).count >= 2
    }

    /// - Parameter searched: The text a search was for.
    /// - Returns: True when it is still the text typed.
    private func isCurrent(_ searched: String) -> Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines) == searched
    }

    /// A place for a search result, named in full.
    /// - Parameter result: The result.
    /// - Returns: The place.
    func place(from result: GeocodingResult) -> Place {
        Place(name: result.displayName, coordinate: result.coordinate)
    }

    /// A blank name falls back to the coordinate in `format`.
    /// - Parameters:
    ///   - coordinate: The coordinate.
    ///   - name: The name typed.
    ///   - format: The coordinate format; decimal by default.
    /// - Returns: The place.
    func place(from coordinate: Coordinate, name: String, format: CoordinateFormat = .decimal) -> Place {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = Formatters.coordinate(coordinate, format: format)
        return Place(name: trimmed.isEmpty ? fallback : trimmed, coordinate: coordinate)
    }
}

/// Search by name or type coordinates, then pick the result to save it.
struct AddPlaceView: View {
    /// The app's model.
    let model: AppModel
    /// The search.
    @State private var search: AddPlaceViewModel
    /// The name for a typed coordinate.
    @State private var coordinateName = ""
    /// Closes the screen.
    @Environment(\.dismiss) private var dismiss

    /// - Parameter model: The app's model.
    init(model: AppModel) {
        self.model = model
        _search = State(initialValue: AddPlaceViewModel(client: model.client))
    }

    /// The view's content.
    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField(text: $search.query) {
                        Text("City, place or coordinates", comment: "Placeholder of the add-place search field")
                    }
                    #if os(iOS)
                    .textInputAutocapitalization(.words)
                    #endif
                    .autocorrectionDisabled()
                    #if os(macOS)
                    // A Mac list footer stays on one line and truncates; as a row the hint wraps.
                    coordinateHint
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    #endif
                } footer: {
                    #if os(iOS)
                    coordinateHint
                    #endif
                }
                if let coordinate = search.parsedCoordinate {
                    coordinateSection(coordinate)
                } else if search.coordinatesOutOfRange {
                    Section {
                        Label {
                            Text("Coordinates out of range", comment: "Shown when typed coordinates are not valid")
                        } icon: {
                            Image(systemName: "exclamationmark.triangle")
                        }
                        .foregroundStyle(.orange)
                    }
                } else if search.searchFailed {
                    Section {
                        Label {
                            Text("Couldn’t search — check your connection", comment: "Shown when the place search failed")
                        } icon: {
                            Image(systemName: "wifi.slash")
                        }
                        .foregroundStyle(.orange)
                    }
                } else if !search.results.isEmpty {
                    Section {
                        ForEach(search.results) { result in
                            Button { add(search.place(from: result)) } label: {
                                VStack(alignment: .leading) {
                                    Text(verbatim: result.name).foregroundStyle(.primary)
                                    let detail = [result.admin1, result.country].compactMap { $0 }.joined(separator: ", ")
                                    if !detail.isEmpty {
                                        Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }
                                // The whole row is tappable, not just the text.
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .overlay {
                if search.isSearching && search.results.isEmpty { ProgressView() }
            }
            .navigationTitle(Text("Add a place", comment: "Title of the add-place screen"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text("Cancel", comment: "Button: dismiss without saving") }
                }
            }
            .task(id: search.query) { await search.update() }
            .onChange(of: search.parsedCoordinate) { _, coordinate in
                coordinateName = coordinate.map {
                    Formatters.coordinate($0, format: model.settings.coordinateFormat)
                } ?? ""
            }
        }
        #if os(macOS)
        // A Mac sheet sizes to its content, which a list doesn't give: room for the field and results.
        // About 420×480 in all, Cancel bar included, as the places sheet.
        .frame(width: 420, height: 415)
        #endif
        .preferredColorScheme(.dark)
    }

    /// The hint about coordinate formats.
    private var coordinateHint: Text {
        Text("Coordinates can be decimal (48.86, 2.35) or degrees, minutes, seconds.", comment: "Hint under the add-place search field")
    }

    /// The name field and button for a typed coordinate.
    /// - Parameter coordinate: The coordinate.
    /// - Returns: The section.
    private func coordinateSection(_ coordinate: Coordinate) -> some View {
        Section {
            TextField(text: $coordinateName) {
                Text("Name", comment: "Placeholder of the place name field")
            }
            Button { add(search.place(from: coordinate, name: coordinateName, format: model.settings.coordinateFormat)) } label: {
                Label {
                    Text("Use coordinates", comment: "Button: save a place at the typed coordinates")
                } icon: {
                    Image(systemName: "mappin.and.ellipse")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
        }
    }

    /// - Parameter place: The place picked.
    private func add(_ place: Place) {
        // A place within about 1 km of a saved one is the same place: select it instead of duplicating.
        let target = model.places.savedPlace(near: place.coordinate) ?? place
        if target.id == place.id { model.places.add(place) }
        model.forecast.selectedPlaceID = target.id
        Task { await model.forecast.load() }
        // A new place gets its Bortle class (a place that was already saved is left alone by the policy).
        Task { await model.autoBortle?.update(placeID: target.id) }
        dismiss()
    }
}

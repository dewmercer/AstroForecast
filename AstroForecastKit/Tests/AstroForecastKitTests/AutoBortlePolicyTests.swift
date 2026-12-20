// AstroForecastKit/Tests/AstroForecastKitTests/AutoBortlePolicyTests.swift
//
// Purpose:
//   Tests for the automatic Bortle rules (when a place needs a lookup, how a result is applied) and for the
//   place fields and distance they rest on.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import Foundation
import Testing
@testable import AstroForecastKit

/// Tests for `AutoBortlePolicy`, the automatic-class fields of `Place` and `Coordinate.distanceKilometres`.
struct AutoBortlePolicyTests {
    /// London.
    private let london = Coordinate(latitude: 51.5072, longitude: -0.1276)!
    /// A point 10.0 km north of London (one degree of latitude is about 111.19 km, a hair under the 111.195 km the formula uses, so this is just over 10 km).
    private var tenKmNorth: Coordinate {
        Coordinate(latitude: 51.5072 + 10.0 / 111.19, longitude: -0.1276)!
    }

    /// - Parameters:
    ///   - bortle: The class, or nil.
    ///   - automatic: Whether the class was found automatically.
    ///   - current: Whether the place is the current location.
    ///   - pulledAt: Where the class was pulled.
    /// - Returns: A place at London.
    private func place(bortle: Int? = nil, automatic: Bool = false, current: Bool = false,
                       pulledAt: Coordinate? = nil) -> Place {
        Place(name: "London", coordinate: london, isCurrentLocation: current, bortle: bortle,
              bortleIsAutomatic: automatic, bortlePulledAt: pulledAt)
    }

    /// Test: A place file written before the new fields existed still decodes.
    @Test func decodesPlaceWithoutNewFields() throws {
        let json = """
        {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Paris","coordinate":{"latitude":48.85,"longitude":2.35},\
        "isCurrentLocation":false,"bortle":6}
        """
        let place = try JSONDecoder().decode(Place.self, from: Data(json.utf8))
        #expect(place.bortle == 6)
        #expect(place.bortleIsAutomatic == false)
        #expect(place.bortlePulledAt == nil)
    }

    /// Test: The new fields survive an encode and decode.
    @Test func roundTripsNewFields() throws {
        let original = place(bortle: 5, automatic: true, current: true, pulledAt: london)
        let decoded = try JSONDecoder().decode(Place.self, from: JSONEncoder().encode(original))
        #expect(decoded == original)
    }

    /// Test: London to Paris is about 344 km.
    @Test func distanceLondonToParisIsAbout344Km() {
        let paris = Coordinate(latitude: 48.8566, longitude: 2.3522)!
        #expect(abs(london.distanceKilometres(to: paris) - 343.6) < 1.5)
        #expect(london.distanceKilometres(to: london) == 0)
    }

    /// Test: With the setting off no place needs a lookup.
    @Test func settingOffNeverNeedsLookup() {
        #expect(!AutoBortlePolicy.needsLookup(for: place(), settingOn: false))
        #expect(!AutoBortlePolicy.needsLookup(for: place(current: true), settingOn: false))
    }

    /// Test: A class the user set never needs a lookup.
    @Test func handSetClassNeverNeedsLookup() {
        #expect(!AutoBortlePolicy.needsLookup(for: place(bortle: 4), settingOn: true))
        #expect(!AutoBortlePolicy.needsLookup(for: place(bortle: 4, current: true), settingOn: true))
    }

    /// Test: A place with no class needs one.
    @Test func newPlaceWithoutClassNeedsLookup() {
        #expect(AutoBortlePolicy.needsLookup(for: place(), settingOn: true))
    }

    /// Test: A saved place that already has an automatic class does not look up again.
    @Test func savedPlaceWithAutomaticClassDoesNot() {
        #expect(!AutoBortlePolicy.needsLookup(for: place(bortle: 7, automatic: true, pulledAt: london), settingOn: true))
    }

    /// Test: The current location a little under 10 km from its pull point does not look up again.
    @Test func currentLocationUnderTenKmDoesNot() {
        let nine = Coordinate(latitude: 51.5072 + 9.9 / 111.19, longitude: -0.1276)!
        let current = Place(name: "Here", coordinate: nine, isCurrentLocation: true, bortle: 7,
                            bortleIsAutomatic: true, bortlePulledAt: london)
        #expect(!AutoBortlePolicy.needsLookup(for: current, settingOn: true))
    }

    /// Test: The current location 10 km from its pull point looks up again.
    @Test func currentLocationAtTenKmDoes() {
        let current = Place(name: "Here", coordinate: tenKmNorth, isCurrentLocation: true, bortle: 7,
                            bortleIsAutomatic: true, bortlePulledAt: london)
        #expect(AutoBortlePolicy.needsLookup(for: current, settingOn: true))
    }

    /// Test: An automatic class with no recorded pull point on the current location is looked up again.
    @Test func currentLocationWithoutPullPointDoes() {
        #expect(AutoBortlePolicy.needsLookup(for: place(bortle: 7, automatic: true, current: true), settingOn: true))
    }

    /// Test: Applying a result never replaces a class the user set.
    @Test func applyingNeverReplacesHandSetClass() {
        let result = AutoBortlePolicy.applying(9, pulledAt: london, to: place(bortle: 3))
        #expect(result.bortle == 3)
        #expect(!result.bortleIsAutomatic)
    }

    /// Test: Applying a class marks it automatic and records where it was pulled.
    @Test func applyingSetsAutomaticClassAndPullPoint() {
        let result = AutoBortlePolicy.applying(8, pulledAt: london, to: place())
        #expect(result.bortle == 8)
        #expect(result.bortleIsAutomatic)
        #expect(result.bortlePulledAt == london)
    }

    /// Test: Applying nil clears an automatic class and its pull point.
    @Test func applyingNilClearsAutomaticClass() {
        let result = AutoBortlePolicy.applying(nil, pulledAt: london, to: place(bortle: 8, automatic: true, pulledAt: london))
        #expect(result.bortle == nil)
        #expect(!result.bortleIsAutomatic)
        #expect(result.bortlePulledAt == nil)
    }
}

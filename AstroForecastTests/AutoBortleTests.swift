// AstroForecastTests/AutoBortleTests.swift
//
// Purpose:
//   Tests for the automatic Bortle service: new places, the setting, hand-set classes, failures and their
//   notice, a missing key, overlapping lookups and the current location's 10 km rule.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// A fake light-pollution service: answers a set class or throws, counts requests and can hold them.
@MainActor
private final class FakeLookup {
    /// What each lookup does: a class, or an error.
    var result: Result<Int, Error> = .success(8)
    /// Every coordinate looked up, in order.
    private(set) var coordinates: [Coordinate] = []
    /// Whether lookups wait until `release()`.
    var holds = false
    /// Lookups waiting.
    private var held: [CheckedContinuation<Void, Never>] = []

    /// The lookup closure the service is given.
    var closure: @MainActor (Coordinate) async throws -> Int {
        { [self] coordinate in
            coordinates.append(coordinate)
            if holds { await withCheckedContinuation { held.append($0) } }
            return try result.get()
        }
    }

    /// Lets every held lookup finish.
    func release() {
        holds = false
        let waiting = held
        held = []
        for continuation in waiting { continuation.resume() }
    }
}

/// Tests for `AutoBortle`.
@MainActor
struct AutoBortleTests {
    /// London.
    private let london = Coordinate(latitude: 51.51, longitude: -0.13)!

    /// Everything a test needs.
    private struct Rig {
        /// The places.
        let places: PlaceStore
        /// The settings.
        let settings: AppSettings
        /// The fake service.
        let lookup: FakeLookup
        /// The service under test.
        let service: AutoBortle
    }

    /// - Parameter settingOn: Whether the setting is on.
    /// - Returns: A rig over a temporary places file and an in-memory defaults suite.
    private func makeRig(settingOn: Bool = true) -> Rig {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("AutoBortleTests-\(UUID().uuidString)").appendingPathComponent("places.json")
        let places = PlaceStore(fileURL: file)
        let settings = AppSettings(
            defaults: UserDefaults(suiteName: "AutoBortleTests-\(UUID().uuidString)")!,
            notificationCenter: FakeNotificationCenter()
        )
        settings.autoBortle = settingOn
        let lookup = FakeLookup()
        return Rig(places: places, settings: settings, lookup: lookup,
                   service: AutoBortle(places: places, settings: settings, lookup: lookup.closure))
    }

    /// Test: A new place with no class gets an automatic one.
    @Test func newPlaceGetsAutomaticClass() async {
        let rig = makeRig()
        let place = Place(name: "London", coordinate: london)
        rig.places.add(place)
        await rig.service.update(placeID: place.id)
        #expect(rig.places.saved[0].bortle == 8)
        #expect(rig.places.saved[0].bortleIsAutomatic)
        #expect(!rig.service.failureNotice)
    }

    /// Test: With the setting off nothing is looked up.
    @Test func settingOffDoesNothing() async {
        let rig = makeRig(settingOn: false)
        let place = Place(name: "London", coordinate: london)
        rig.places.add(place)
        await rig.service.update(placeID: place.id)
        #expect(rig.places.saved[0].bortle == nil)
        #expect(rig.lookup.coordinates.isEmpty)
    }

    /// Test: A class the user set is not looked up or replaced.
    @Test func handSetClassIsNotReplaced() async {
        let rig = makeRig()
        let place = Place(name: "London", coordinate: london, bortle: 4)
        rig.places.add(place)
        await rig.service.update(placeID: place.id)
        #expect(rig.places.saved[0].bortle == 4)
        #expect(rig.lookup.coordinates.isEmpty)
    }

    /// Test: A failure leaves the place uncapped.
    @Test func failureLeavesPlaceUncapped() async {
        let rig = makeRig()
        rig.lookup.result = .failure(URLError(.notConnectedToInternet))
        let place = Place(name: "London", coordinate: london)
        rig.places.add(place)
        await rig.service.update(placeID: place.id)
        #expect(rig.places.saved[0].bortle == nil)
    }

    /// Test: Two failed refreshes raise the notice once; dismissing it does not bring it back until a success.
    @Test func failureSetsNoticeOnceAcrossTwoRefreshes() async {
        let rig = makeRig()
        rig.lookup.result = .failure(URLError(.timedOut))
        let place = Place(name: "London", coordinate: london)
        rig.places.add(place)
        await rig.service.update(placeID: place.id)
        #expect(rig.service.failureNotice)
        rig.service.dismissNotice()
        await rig.service.update(placeID: place.id)
        #expect(!rig.service.failureNotice)
        #expect(rig.lookup.coordinates.count == 2)
        rig.lookup.result = .success(6)
        await rig.service.update(placeID: place.id)
        rig.places.setBortle(id: place.id, to: nil)
        rig.lookup.result = .failure(URLError(.timedOut))
        await rig.service.update(placeID: place.id)
        #expect(rig.service.failureNotice)
    }

    /// Test: A missing key is silent.
    @Test func missingKeyIsSilent() async {
        let rig = makeRig()
        rig.lookup.result = .failure(LightPollutionError.missingKey)
        let place = Place(name: "London", coordinate: london)
        rig.places.add(place)
        await rig.service.update(placeID: place.id)
        #expect(!rig.service.failureNotice)
        #expect(rig.places.saved[0].bortle == nil)
    }

    /// Test: A lookup cancelled with its refresh is not a failure and raises no notice.
    @Test func cancelledLookupIsSilent() async {
        let rig = makeRig()
        let place = Place(name: "London", coordinate: london)
        rig.places.add(place)
        for error in [CancellationError() as Error, URLError(.cancelled)] {
            rig.lookup.result = .failure(error)
            await rig.service.update(placeID: place.id)
            #expect(!rig.service.failureNotice)
        }
    }

    /// Test: A second update while one is in flight makes no second request.
    @Test func secondUpdateWhileInFlightMakesOneRequest() async {
        let rig = makeRig()
        rig.lookup.holds = true
        let place = Place(name: "London", coordinate: london)
        rig.places.add(place)
        async let first: Void = rig.service.update(placeID: place.id)
        await Task.yield()
        await rig.service.update(placeID: place.id)
        rig.lookup.release()
        await first
        #expect(rig.lookup.coordinates.count == 1)
    }

    /// Test: The current location looks up again once it is 10 km from where its class was pulled.
    @Test func currentLocationRelookedUpAtTenKm() async {
        let rig = makeRig()
        rig.places.updateCurrentLocation(london, name: "London")
        let id = rig.places.current!.id
        await rig.service.update(placeID: id)
        #expect(rig.lookup.coordinates.count == 1)
        rig.places.updateCurrentLocation(Coordinate(latitude: 51.61, longitude: -0.13)!, name: "North")
        await rig.service.update(placeID: id)
        #expect(rig.lookup.coordinates.count == 2)
    }

    /// Test: The current location does not look up again when it has moved under 10 km.
    @Test func currentLocationNotRelookedUnderTenKm() async {
        let rig = makeRig()
        rig.places.updateCurrentLocation(london, name: "London")
        let id = rig.places.current!.id
        await rig.service.update(placeID: id)
        rig.places.updateCurrentLocation(Coordinate(latitude: 51.55, longitude: -0.13)!, name: "London")
        await rig.service.update(placeID: id)
        #expect(rig.lookup.coordinates.count == 1)
    }

    /// Test: A failed lookup beyond 10 km clears the stale class rather than keeping it.
    @Test func staleClassClearedOnFailureBeyondTenKm() async {
        let rig = makeRig()
        rig.places.updateCurrentLocation(london, name: "London")
        let id = rig.places.current!.id
        await rig.service.update(placeID: id)
        #expect(rig.places.current?.bortle == 8)
        rig.places.updateCurrentLocation(Coordinate(latitude: 51.71, longitude: -0.13)!, name: "Far")
        rig.lookup.result = .failure(URLError(.notConnectedToInternet))
        await rig.service.update(placeID: id)
        #expect(rig.places.current?.bortle == nil)
    }

    /// Test: Turning the setting on looks up places without a class and leaves those that have one.
    @Test func updateAllLooksUpOnlyPlacesThatNeedIt() async {
        let rig = makeRig()
        let rome = Place(name: "Rome", coordinate: Coordinate(latitude: 41.9, longitude: 12.5)!, bortle: 4)
        let paris = Place(name: "Paris", coordinate: Coordinate(latitude: 48.86, longitude: 2.35)!)
        rig.places.add(rome)
        rig.places.add(paris)
        await rig.service.updateAll()
        #expect(rig.places.saved[0].bortle == 4)
        #expect(rig.places.saved[1].bortle == 8)
        #expect(rig.lookup.coordinates.count == 1)
    }

    /// Test: A place saved while offline is looked up at the next update.
    @Test func offlineSaveThenNextRefreshRetries() async {
        let rig = makeRig()
        rig.lookup.result = .failure(URLError(.notConnectedToInternet))
        let place = Place(name: "London", coordinate: london)
        rig.places.add(place)
        await rig.service.update(placeID: place.id)
        #expect(rig.places.saved[0].bortle == nil)
        rig.lookup.result = .success(9)
        await rig.service.update(placeID: place.id)
        #expect(rig.places.saved[0].bortle == 9)
    }
}

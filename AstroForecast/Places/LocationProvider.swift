// AstroForecast/Places/LocationProvider.swift
//
// Purpose:
//   Location services for the current-location place: When-In-Use permission, one-shot fixes shared by
//   concurrent callers, and a reverse-geocoded name.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import CoreLocation
import Foundation
import Observation

/// What the app needs from location services; a seam for tests.
@MainActor
protocol LocationProviding: AnyObject, Sendable {
    /// The current authorization status.
    var authorization: CLAuthorizationStatus { get }
    /// Whether location may be used.
    var isAuthorized: Bool { get }
    /// Asks for When-In-Use permission.
    func requestWhenInUse()
    /// A single location fix, or nil when not authorized or the fix fails.
    /// - Returns: The coordinate, or nil.
    func currentCoordinate() async -> Coordinate?
    /// The locality name for a coordinate, or nil when reverse geocoding fails.
    /// - Parameter coordinate: The coordinate.
    /// - Returns: The name, or nil.
    func placeName(for coordinate: Coordinate) async -> String?
}

/// When-In-Use location access: one-shot fixes and a reverse-geocoded name.
@MainActor @Observable
final class LocationProvider: NSObject, LocationProviding {
    /// The current authorization status, kept up to date by the delegate.
    var authorization: CLAuthorizationStatus

    /// The location manager.
    @ObservationIgnored private let manager = CLLocationManager()
    /// The reverse geocoder.
    @ObservationIgnored private let geocoder = CLGeocoder()
    /// Callers waiting on the in-flight `requestLocation()`; all get the same fix.
    @ObservationIgnored private var waiting: [CheckedContinuation<Coordinate?, Never>] = []

    /// Whether location may be used.
    var isAuthorized: Bool {
        #if os(iOS)
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
        #else
        // macOS has no When-In-Use status: a granted request reports Always.
        authorization == .authorizedAlways
        #endif
    }

    /// Creates the provider with kilometre accuracy.
    override init() {
        authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// Asks for When-In-Use permission.
    func requestWhenInUse() {
        manager.requestWhenInUseAuthorization()
    }

    /// A single location fix, or nil when not authorized or the fix fails.
    /// - Returns: The coordinate, or nil.
    func currentCoordinate() async -> Coordinate? {
        guard isAuthorized else { return nil }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            if waiting.count == 1 { manager.requestLocation() }
        }
    }

    /// The locality name for a coordinate, or nil when reverse geocoding fails.
    /// - Parameter coordinate: The coordinate.
    /// - Returns: The town's name, else the place's, or nil.
    func placeName(for coordinate: Coordinate) async -> String? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let placemark = try? await geocoder.reverseGeocodeLocation(location).first
        return placemark?.locality ?? placemark?.name
    }

    /// Hands a fix (or nil) to every waiting caller.
    /// - Parameter coordinate: The fix, or nil.
    private func finish(with coordinate: Coordinate?) {
        let continuations = waiting
        waiting.removeAll()
        continuations.forEach { $0.resume(returning: coordinate) }
    }
}

// CLLocationManager calls back on the thread it was created on, which is the main thread here.
/// Location manager callbacks.
extension LocationProvider: CLLocationManagerDelegate {
    /// Records the new status; losing permission ends any wait with nil.
    /// - Parameter manager: The location manager.
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            authorization = status
            if !isAuthorized { finish(with: nil) }
        }
    }

    /// Hands the latest fix to the waiting callers.
    /// - Parameters:
    ///   - manager: The location manager.
    ///   - locations: The fixes, latest last.
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coordinate = locations.last.flatMap {
            Coordinate(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        }
        MainActor.assumeIsolated { finish(with: coordinate) }
    }

    /// Ends the wait with nil.
    /// - Parameters:
    ///   - manager: The location manager.
    ///   - error: Why the fix failed.
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { finish(with: nil) }
    }
}

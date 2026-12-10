import AstroForecastKit
import CoreLocation
import Foundation
import Observation

/// What the app needs from location services; a seam for tests.
@MainActor
protocol LocationProviding: AnyObject, Sendable {
    var authorization: CLAuthorizationStatus { get }
    var isAuthorized: Bool { get }
    func requestWhenInUse()
    /// A single location fix, or nil when not authorized or the fix fails.
    func currentCoordinate() async -> Coordinate?
    /// The locality name for a coordinate, or nil when reverse geocoding fails.
    func placeName(for coordinate: Coordinate) async -> String?
}

/// When-In-Use location access: one-shot fixes and a reverse-geocoded name.
@MainActor @Observable
final class LocationProvider: NSObject, LocationProviding {
    var authorization: CLAuthorizationStatus

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let geocoder = CLGeocoder()
    /// Callers waiting on the in-flight `requestLocation()`; all get the same fix.
    @ObservationIgnored private var waiting: [CheckedContinuation<Coordinate?, Never>] = []

    var isAuthorized: Bool {
        authorization == .authorizedWhenInUse || authorization == .authorizedAlways
    }

    override init() {
        authorization = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func requestWhenInUse() {
        manager.requestWhenInUseAuthorization()
    }

    /// A single location fix, or nil when not authorized or the fix fails.
    func currentCoordinate() async -> Coordinate? {
        guard isAuthorized else { return nil }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            if waiting.count == 1 { manager.requestLocation() }
        }
    }

    /// The locality name for a coordinate, or nil when reverse geocoding fails.
    func placeName(for coordinate: Coordinate) async -> String? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let placemark = try? await geocoder.reverseGeocodeLocation(location).first
        return placemark?.locality ?? placemark?.name
    }

    static func formatted(_ coordinate: Coordinate) -> String {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2))
        let latitude = coordinate.latitude.formatted(style)
        let longitude = coordinate.longitude.formatted(style)
        return String(localized: "\(latitude)°, \(longitude)°", comment: "A coordinate: latitude, longitude")
    }

    private func finish(with coordinate: Coordinate?) {
        let continuations = waiting
        waiting.removeAll()
        continuations.forEach { $0.resume(returning: coordinate) }
    }
}

// CLLocationManager calls back on the thread it was created on, which is the main thread here.
extension LocationProvider: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            authorization = status
            if !isAuthorized { finish(with: nil) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coordinate = locations.last.flatMap {
            Coordinate(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
        }
        MainActor.assumeIsolated { finish(with: coordinate) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { finish(with: nil) }
    }
}

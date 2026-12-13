// AstroForecastTests/ForecastShareTests.swift
//
// Purpose:
//   Tests for sharing a night: the shared text and image content.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import Foundation
import Testing
@testable import AstroForecast

/// Tests for Forecast Share.
@MainActor
struct ForecastShareTests {
    /// British English, 24-hour.
    private let gb = Locale(identifier: "en_GB")
    /// London.
    private let london = Coordinate(latitude: 51.51, longitude: -0.13)!

    /// - Returns: The first night of the moonlit London sample.
    private func tonight() -> NightForecast {
        ForecastBuilder.build(
            MoonlitLondon.bundle(fetchedAt: MoonlitLondon.afternoon), coordinate: london, now: MoonlitLondon.afternoon
        )[0]
    }

    /// The text that travels with the image: the night and place, each score with its best window, and the source.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func textNamesTheNightScoresAndSource() throws {
        let night = tonight()
        let zone = night.window.timeZone
        let text = ForecastShare.text(
            night: night, isTonight: true, placeName: "London", timeZone: zone, speedUnit: .milesPerHour, locale: gb
        )
        let lines = text.components(separatedBy: "\n")
        #expect(lines.first == "Tonight · Wed 23 Dec · London")
        let planetary = try #require(lines.first { $0.hasPrefix("Planetary: ") })
        let deepSky = try #require(lines.first { $0.hasPrefix("Deep sky: ") })
        #expect(planetary.contains(String(localized: night.planetary.rating.label)))
        if let window = night.deepSky.window, night.deepSky.rating > .bad {
            #expect(deepSky.contains(Formatters.bestWindow(window, in: zone, locale: gb)))
        }
        #expect(lines.last == "Astro Forecast · Weather data by Open-Meteo.com")
    }

    /// Test: Later nights are named by date.
    @Test func laterNightsAreNamedByDate() {
        let night = ForecastBuilder.build(
            MoonlitLondon.bundle(fetchedAt: MoonlitLondon.afternoon), coordinate: london, now: MoonlitLondon.afternoon
        )[1]
        let text = ForecastShare.text(
            night: night, isTonight: false, placeName: "London", timeZone: night.window.timeZone,
            speedUnit: .milesPerHour, locale: gb
        )
        #expect(text.hasPrefix("Thu 24 Dec · London\n"))
    }

    /// The card renders to an image of a fixed width (in points), whatever the screen.
    /// - Throws: Any error from the code under test or its fixtures, which fails the test.
    @Test func cardRendersToAnImage() throws {
        let storage = TestStorage()
        let settings = AppSettings(defaults: storage.defaults, notificationCenter: FakeNotificationCenter())
        let data = try #require(ForecastShare.png(night: tonight(), isTonight: true, placeName: "London", settings: settings))
        let size = try #require(ForecastShare.pixelSize(ofPNG: data))
        #expect(size.width == ForecastShare.cardWidth * ForecastShare.scale)
        #expect(size.height > size.width / 3)
    }
}

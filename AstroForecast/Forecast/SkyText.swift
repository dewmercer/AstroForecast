// AstroForecast/Forecast/SkyText.swift
//
// Purpose:
//   The text of a night's "What's up" lines (planets, deep-sky objects, meteor showers, lunar
//   eclipses), their names, and the section that lists them.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// The lines of a night's "What's up" section.
enum SkyText {
    /// "Jupiter · up 21:10–06:20 · highest 52° at 04:40"
    /// - Parameters:
    ///   - planet: The planet's visibility.
    ///   - timeZone: The zone times are shown in.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The line.
    static func planet(_ planet: PlanetVisibility, timeZone: TimeZone, locale: Locale = DisplayClock.shared.locale) -> String {
        let name = localized(planet.planet.name, locale)
        let up = Formatters.interval(planet.visible, in: timeZone, locale: locale)
        let height = Formatters.degrees(planet.highestAltitude, locale: locale)
        let time = Formatters.time(planet.highestAt, in: timeZone, locale: locale)
        return String(localized: "\(name) · up \(up) · highest \(height) at \(time)", locale: locale,
                      comment: "What's up: a planet, when it is well up, and its highest altitude and when")
    }

    /// "M31 · galaxy · highest 80° at 19:40"
    /// - Parameters:
    ///   - visible: The object's visibility.
    ///   - timeZone: The zone times are shown in.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The line.
    static func deepSky(_ visible: DeepSkyVisibility, timeZone: TimeZone, locale: Locale = DisplayClock.shared.locale) -> String {
        let kind = localized(visible.object.type.name, locale)
        let height = Formatters.degrees(visible.highestAltitude, locale: locale)
        let time = Formatters.time(visible.highestAt, in: timeZone, locale: locale)
        return String(localized: "\(visible.object.id) · \(kind) · highest \(height) at \(time)", locale: locale,
                      comment: "What's up: a deep-sky object's catalogue number, its kind, and its highest altitude and when")
    }

    /// "Geminids · peak Mon 14 Dec · up to 150 an hour", or "peak tonight" on the night of the peak.
    /// - Parameters:
    ///   - active: The active shower.
    ///   - evening: The night's evening date.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The line.
    static func shower(_ active: ActiveShower, evening: DateComponents, locale: Locale = DisplayClock.shared.locale) -> String {
        let name = localized(active.shower.name, locale)
        let rate = active.shower.zenithalHourlyRate
        if active.peak.year == evening.year, active.peak.month == evening.month, active.peak.day == evening.day {
            return String(localized: "\(name) · peak tonight · up to \(rate) an hour", locale: locale,
                          comment: "What's up: a meteor shower that peaks tonight, and its hourly rate at best")
        }
        let peak = Formatters.day(active.peak, locale: locale)
        return String(localized: "\(name) · peak \(peak) · up to \(rate) an hour", locale: locale,
                      comment: "What's up: an active meteor shower, the date of its peak, and its hourly rate at best")
    }

    /// "Total lunar eclipse · 17:27–20:56 · totality 18:31–19:53", or "Partial lunar eclipse · 17:27–20:56".
    /// - Parameters:
    ///   - eclipse: The eclipse.
    ///   - timeZone: The zone times are shown in.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The line.
    static func eclipse(_ eclipse: LunarEclipse, timeZone: TimeZone, locale: Locale = DisplayClock.shared.locale) -> String {
        let partial = Formatters.interval(eclipse.partialPhase, in: timeZone, locale: locale)
        if let totality = eclipse.totality {
            let total = Formatters.interval(totality, in: timeZone, locale: locale)
            return String(localized: "Total lunar eclipse · \(partial) · totality \(total)", locale: locale,
                          comment: "What's up: a total lunar eclipse, its partial phases' span, then totality")
        }
        return String(localized: "Partial lunar eclipse · \(partial)", locale: locale,
                      comment: "What's up: a partial lunar eclipse and its span")
    }

    /// - Parameters:
    ///   - resource: A localized string.
    ///   - locale: The locale.
    /// - Returns: The string in that locale.
    private static func localized(_ resource: LocalizedStringResource, _ locale: Locale) -> String {
        var resource = resource
        resource.locale = locale
        return String(localized: resource)
    }
}

/// Display names.
extension Planet {
    /// The planet's name.
    var name: LocalizedStringResource {
        switch self {
        case .mercury: LocalizedStringResource("Mercury", comment: "Planet")
        case .venus: LocalizedStringResource("Venus", comment: "Planet")
        case .mars: LocalizedStringResource("Mars", comment: "Planet")
        case .jupiter: LocalizedStringResource("Jupiter", comment: "Planet")
        case .saturn: LocalizedStringResource("Saturn", comment: "Planet")
        case .uranus: LocalizedStringResource("Uranus", comment: "Planet")
        case .neptune: LocalizedStringResource("Neptune", comment: "Planet")
        }
    }
}

/// Display names.
extension DeepSkyType {
    /// The kind's name, in lower case.
    var name: LocalizedStringResource {
        switch self {
        case .galaxy: LocalizedStringResource("galaxy", comment: "What's up: a kind of deep-sky object")
        case .globularCluster: LocalizedStringResource("globular cluster", comment: "What's up: a kind of deep-sky object")
        case .openCluster: LocalizedStringResource("open cluster", comment: "What's up: a kind of deep-sky object")
        case .nebula: LocalizedStringResource("nebula", comment: "What's up: a kind of deep-sky object")
        case .planetaryNebula: LocalizedStringResource("planetary nebula", comment: "What's up: a kind of deep-sky object")
        case .supernovaRemnant: LocalizedStringResource("supernova remnant", comment: "What's up: a kind of deep-sky object")
        }
    }
}

/// Display names.
extension MeteorShower {
    /// The shower's name.
    var name: LocalizedStringResource {
        switch self {
        case .quadrantids: LocalizedStringResource("Quadrantids", comment: "Meteor shower")
        case .lyrids: LocalizedStringResource("Lyrids", comment: "Meteor shower")
        case .etaAquariids: LocalizedStringResource("Eta Aquariids", comment: "Meteor shower")
        case .southernDeltaAquariids: LocalizedStringResource("Southern Delta Aquariids", comment: "Meteor shower")
        case .perseids: LocalizedStringResource("Perseids", comment: "Meteor shower")
        case .draconids: LocalizedStringResource("Draconids", comment: "Meteor shower")
        case .orionids: LocalizedStringResource("Orionids", comment: "Meteor shower")
        case .leonids: LocalizedStringResource("Leonids", comment: "Meteor shower")
        case .geminids: LocalizedStringResource("Geminids", comment: "Meteor shower")
        case .ursids: LocalizedStringResource("Ursids", comment: "Meteor shower")
        }
    }
}

/// A night's "What's up" section: a lunar eclipse first, then planets in the order they are highest, then showers.
struct SkySection: View {
    /// What's up.
    let sky: SkyTonight
    /// The night's evening date.
    let evening: DateComponents
    /// The zone times are shown in.
    let timeZone: TimeZone

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What's up", comment: "Heading: planets, meteor showers and eclipses on a night")
                .font(.headline)
            Group {
                if let eclipse = sky.lunarEclipse {
                    row("moon.fill", SkyText.eclipse(eclipse, timeZone: timeZone))
                }
                if sky.planets.isEmpty {
                    Text("No planets well up in the dark hours", comment: "What's up: no planet is at least 10° high while it is dark")
                        .foregroundStyle(.secondary)
                }
                ForEach(sky.planets, id: \.planet) { planet in
                    row("circle.circle", SkyText.planet(planet, timeZone: timeZone))
                }
                ForEach(sky.showers, id: \.shower) { shower in
                    row("sparkles", SkyText.shower(shower, evening: evening))
                }
                ForEach(sky.deepSky, id: \.object.id) { visible in
                    row("hurricane", SkyText.deepSky(visible, timeZone: timeZone))
                }
            }
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One line with its symbol.
    /// - Parameters:
    ///   - symbol: The SF Symbol's name.
    ///   - text: The line.
    /// - Returns: The row.
    private func row(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
    }
}

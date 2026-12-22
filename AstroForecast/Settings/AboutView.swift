// AstroForecast/Settings/AboutView.swift
//
// Purpose:
//   The About screen: version, how the scores work, data sources and attribution, privacy and source
//   code links.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import SwiftUI

/// Version, how the forecast works, data sources, privacy and source code.
struct AboutView: View {
    /// The view's content.
    var body: some View {
        List {
            Section {
                LabeledContent {
                    Text(verbatim: Self.version)
                } label: {
                    Text("Version", comment: "About: app version row")
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text(
                        "Astro Forecast gives each night two scores from 1 (Bad) to 5 (Excellent). Planetary is about steadiness, the “seeing” that sharpens planets, the Moon and double stars. Deep sky is about clouds, smoke and haze, transparency and darkness, including how bright the Moon is and how long it is up. You can tell deep sky to ignore the Moon in Settings.",
                        comment: "About: the two scores"
                    )
                    Text(
                        "Seeing is estimated from the jet-stream speed, the wind shear between altitude layers, how the temperature is layered, and the surface wind. Stronger winds and shear mean more turbulent air.",
                        comment: "About: how seeing is estimated"
                    )
                    Text(
                        "Each score comes with a best window: the longest stretch of the night at or near its best, so a clear spell before dawn isn’t hidden by a cloudy evening.",
                        comment: "About: the best window"
                    )
                    Text(
                        "Forecasts get less certain further ahead. From the fourth night on they are faded and marked low confidence.",
                        comment: "About: confidence fades after night 3"
                    )
                    Text(
                        "These scores are a forecast heuristic, not a measurement. Use them to decide whether a night is worth setting up for, then trust what you see at the eyepiece.",
                        comment: "About: heuristic caveat"
                    )
                }
                .font(.subheadline)
                .padding(.vertical, 4)
            } header: {
                Text("What it does and how", comment: "About section: explanation of the scores")
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Link(destination: URL(string: "https://open-meteo.com/")!) {
                        Text("Weather data by Open-Meteo.com", comment: "About: weather data attribution (link)")
                    }
                    Link(destination: Self.ccBy) {
                        Text("Licensed under CC BY 4.0", comment: "About: data license (link)")
                    }
                    .font(.subheadline)
                }
                Text(
                    "Air quality: contains modified Copernicus Atmosphere Monitoring Service information, via the Open-Meteo Air Quality API.",
                    comment: "About: air quality attribution"
                )
                .font(.subheadline)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Place search: Open-Meteo Geocoding API, based on GeoNames data, CC BY 4.0.", comment: "About: geocoding attribution")
                        .font(.subheadline)
                    Link(destination: URL(string: "https://www.geonames.org/")!) {
                        Text(verbatim: "geonames.org")
                    }
                    .font(.subheadline)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        "Light pollution: sky brightness from the World Atlas of Artificial Night Sky Brightness (Falchi et al., 2016), via lightpollutionmap.info.",
                        comment: "About: light pollution attribution"
                    )
                    .font(.subheadline)
                    Link(destination: URL(string: "https://www.lightpollutionmap.info/")!) {
                        Text(verbatim: "lightpollutionmap.info")
                    }
                    .font(.subheadline)
                }
                Text(
                    "Sun and Moon positions computed with algorithms from Jean Meeus, Astronomical Algorithms.",
                    comment: "About: astronomy attribution"
                )
                .font(.subheadline)
                Text(
                    "Planet positions computed from approximate orbital elements by NASA’s Jet Propulsion Laboratory (JPL).",
                    comment: "About: planet data attribution"
                )
                .font(.subheadline)
                Text(
                    "Meteor shower dates and rates based on the International Meteor Organization (IMO) calendar.",
                    comment: "About: meteor shower data attribution"
                )
                .font(.subheadline)
            } header: {
                Text("Data sources", comment: "About section: data sources and attribution")
            }

            Section {
                Link(destination: URL(string: "https://github.com/dewmercer/AstroForecast/blob/main/PRIVACY.md")!) {
                    Text("Privacy statement", comment: "About: link to the privacy statement")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Link(destination: URL(string: "https://github.com/dewmercer/AstroForecast")!) {
                        Text("Source code", comment: "About: link to the source code")
                    }
                    Text("Open source under the MIT License", comment: "About: license of the app's source code")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        #if os(iOS)
        // The Mac's About window has its own title.
        .navigationTitle(Text("About", comment: "Title of the About screen"))
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// The CC BY 4.0 licence page.
    private static let ccBy = URL(string: "https://creativecommons.org/licenses/by/4.0/")!

    /// e.g. "1.0 (build 3)".
    private static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return String(localized: "\(short) (build \(build))", comment: "App version and build number, e.g. '1.0 (build 3)'")
    }
}

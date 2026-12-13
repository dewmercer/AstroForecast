// AstroForecast/Forecast/ForecastShare.swift
//
// Purpose:
//   Sharing a night: renders its card as a PNG with the place and data credit, writes a text summary,
//   and provides the share button and transferable item.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Sharing a night: an image of its card (with the place, the app's name and the data credit) and a text summary,
/// for apps that take only text.
enum ForecastShare {
    /// The card's width in points, and the scale it is rendered at: a crisp image for any screen it lands on.
    static let cardWidth: CGFloat = 360
    /// The render scale.
    static let scale: CGFloat = 3

    /// "Tonight · Thu 10 Dec · London", a line per score ("Planetary: Fair · Best window 07:00–08:00", or the
    /// reason when there is no window worth suggesting), then "Astro Forecast · Weather data by Open-Meteo.com".
    /// - Parameters:
    ///   - night: The night.
    ///   - isTonight: Whether it is tonight.
    ///   - placeName: The place's name.
    ///   - timeZone: The zone times are shown in.
    ///   - speedUnit: The wind-speed unit.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The summary.
    static func text(
        night: NightForecast, isTonight: Bool, placeName: String, timeZone: TimeZone, speedUnit: UnitSpeed,
        locale: Locale = DisplayClock.shared.locale
    ) -> String {
        var lines = ["\(Formatters.nightTitle(night.window, isTonight: isTonight, locale: locale)) · \(placeName)"]
        if night.hours.isEmpty {
            lines.append(String(localized: "No dark hours left to forecast", locale: locale, comment: "A night with no forecast hours"))
        } else {
            for (kind, score) in [(NightScoreKind.planetary, night.planetary), (.deepSky, night.deepSky)] {
                let name = localized(kind.name, locale)
                let rating = localized(score.rating.label, locale)
                var line = String(localized: "\(name): \(rating)", locale: locale, comment: "Shared forecast: a score and its rating, e.g. 'Planetary: Fair'")
                if let window = score.window, score.rating > .bad {
                    line += " · " + Formatters.bestWindow(window, in: timeZone, locale: locale)
                } else {
                    line += " · " + localized(LimitingFactorText.text(score.limitingFactor, for: kind, speedUnit: speedUnit), locale)
                }
                lines.append(line)
            }
        }
        lines.append("Astro Forecast · " + String(localized: "Weather data by Open-Meteo.com", locale: locale, comment: "Credit for the weather data"))
        return lines.joined(separator: "\n")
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

    /// The night's card as a PNG, `cardWidth` points wide at `scale`. Nil if rendering fails.
    /// - Parameters:
    ///   - night: The night.
    ///   - isTonight: Whether it is tonight.
    ///   - placeName: The place's name.
    ///   - settings: The display settings.
    /// - Returns: The PNG data, or nil.
    @MainActor static func png(night: NightForecast, isTonight: Bool, placeName: String, settings: AppSettings) -> Data? {
        let renderer = ImageRenderer(
            content: ShareCard(night: night, isTonight: isTonight, placeName: placeName)
                .environment(settings)
                .environment(\.colorScheme, .dark)
                .frame(width: cardWidth)
        )
        renderer.scale = scale
        renderer.proposedSize = ProposedViewSize(width: cardWidth, height: nil)
        guard let image = renderer.cgImage else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// A PNG's size in pixels.
    /// - Parameter data: The PNG.
    /// - Returns: Its width and height, or nil when it can't be read.
    static func pixelSize(ofPNG data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
        return CGSize(width: width, height: height)
    }
}

/// What the share sheet receives: the card as a PNG (rendered when shared), or its text summary.
struct SharedNight: Transferable {
    /// The night shared.
    let night: NightForecast
    /// Whether it is tonight.
    let isTonight: Bool
    /// The place's name.
    let placeName: String
    /// The display settings.
    let settings: AppSettings
    /// The text summary, for apps that take only text.
    let summary: String

    /// - Parameters:
    ///   - night: The night.
    ///   - isTonight: Whether it is tonight.
    ///   - placeName: The place's name.
    ///   - settings: The display settings.
    @MainActor init(night: NightForecast, isTonight: Bool, placeName: String, settings: AppSettings) {
        self.night = night
        self.isTonight = isTonight
        self.placeName = placeName
        self.settings = settings
        summary = ForecastShare.text(
            night: night, isTonight: isTonight, placeName: placeName,
            timeZone: settings.displayTimeZone(for: night.window.timeZone), speedUnit: settings.resolvedSpeedUnit
        )
    }

    /// The PNG, rendered when shared, else the text summary.
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            guard let data = await item.png() else { throw CocoaError(.fileWriteUnknown) }
            return data
        }
        ProxyRepresentation(exporting: \.summary)
    }

    /// - Returns: The card as a PNG, or nil.
    @MainActor private func png() -> Data? {
        ForecastShare.png(night: night, isTonight: isTonight, placeName: placeName, settings: settings)
    }
}

/// The share button for a night.
struct ShareNightButton: View {
    /// The night shared.
    let night: NightForecast
    /// Whether it is tonight.
    let isTonight: Bool
    /// The place's name.
    let placeName: String
    /// The display settings.
    @Environment(AppSettings.self) private var settings

    /// The view's content.
    var body: some View {
        let item = SharedNight(night: night, isTonight: isTonight, placeName: placeName, settings: settings)
        ShareLink(
            item: item,
            preview: SharePreview(
                Text(verbatim: "\(Formatters.nightTitle(night.window, isTonight: isTonight)) · \(placeName)"),
                image: Image(systemName: "moon.stars")
            )
        )
        .labelStyle(.iconOnly)
    }
}

/// The shared image: the place, the night's card, then the app's name and the data credit, on a night-sky background.
private struct ShareCard: View {
    /// The night shown.
    let night: NightForecast
    /// Whether it is tonight.
    let isTonight: Bool
    /// The place's name.
    let placeName: String

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(verbatim: placeName)
            } icon: {
                Image(systemName: "mappin.and.ellipse")
            }
            .font(.headline)
            NightCard(night: night, isTonight: isTonight)
            HStack {
                Text(verbatim: "Astro Forecast").fontWeight(.semibold)
                Spacer()
                Text("Weather data by Open-Meteo.com", comment: "Credit for the weather data")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(20)
        .foregroundStyle(.primary)
        .background(Color(red: 0.06, green: 0.07, blue: 0.12))
    }
}

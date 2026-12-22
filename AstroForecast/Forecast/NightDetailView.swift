// AstroForecast/Forecast/NightDetailView.swift
//
// Purpose:
//   A night's detail screen: the score header, the hour-by-hour grid from dusk to dawn (with
//   observation windows and scored hours marked), its legend, the VoiceOver hour summary and "What's
//   up".
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// Hour-by-hour conditions from dusk to dawn. The hour columns stretch (up to 64 pt) across a wide view (such as the
/// iPad detail column) and scroll horizontally when the night doesn't fit.
struct NightDetailView: View {
    /// The night shown.
    let night: NightForecast
    /// Whether it is tonight.
    let isTonight: Bool
    /// The place, for what's up in its sky; nil leaves that section out.
    var coordinate: Coordinate?

    /// The display settings.
    @Environment(AppSettings.self) private var settings
    /// The hour whose seeing popover is open, or nil.
    @State private var seeingPopoverHour: Date?

    /// The row labels' width.
    private static let labelWidth: CGFloat = 96
    /// The standard hour column width.
    private static let columnWidth: CGFloat = 44
    /// The widest a stretched column gets, so a short night doesn't spread a few columns across the view.
    private static let maxStretchedColumnWidth: CGFloat = 64
    /// Each row's height.
    private static let rowHeight: CGFloat = 30

    /// The zone times are shown in; the night itself is the place's.
    private var timeZone: TimeZone { settings.displayTimeZone(for: night.window.timeZone) }
    /// The wind-speed unit.
    private var speedUnit: UnitSpeed { settings.resolvedSpeedUnit }
    /// The temperature unit.
    private var temperatureUnit: UnitTemperature { settings.resolvedTemperatureUnit }

    /// The view's content.
    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                header
                grid
                legend
                if let coordinate {
                    SkySection(sky: SkyCache.shared.sky(window: night.window, coordinate: coordinate),
                               evening: night.window.eveningDate, timeZone: timeZone)
                        .padding(.top, 8)
                }
            }
            .padding()
        }
        .navigationTitle(Text(verbatim: Formatters.nightTitle(night.window, isTonight: isTonight)))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    // MARK: Header

    /// Both scores in full, the Moon line and the time-zone note.
    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: DarknessText.text(night.window, isTonight: isTonight, timeZone: timeZone))
                .foregroundStyle(.secondary)
            Text(verbatim: MoonText.detail(night.moon, timeZone: timeZone))
                .foregroundStyle(.secondary)
            ScoreLine(kind: .planetary, score: night.planetary, confidence: night.seeingConfidence,
                      style: .full, timeZone: timeZone)
            ScoreLine(kind: .deepSky, score: night.deepSky, confidence: night.confidence,
                      style: .full, timeZone: timeZone)
            if night.modelsDisagree, let spread = night.cloudSpread {
                Text("The weather models disagree on cloud: \(Int(spread.rounded())) points apart on average.",
                     comment: "Night detail: the global models' cloud forecasts differ this much, in percentage points")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if night.isLowConfidence {
                LowConfidenceCaption()
            }
            TimeZoneNote(placeTimeZone: night.window.timeZone)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Grid

    /// The column width that fits `hourCount` columns into `available` points, up to 64, or `nil` when
    /// they'd be narrower than the standard width, in which case the grid scrolls.
    /// - Parameters:
    ///   - available: The width available for the hour columns.
    ///   - hourCount: The number of hours.
    /// - Returns: The stretched width, or nil to use the standard width.
    static func stretchedColumnWidth(available: CGFloat, hourCount: Int) -> CGFloat? {
        guard hourCount > 0 else { return nil }
        let width = available / CGFloat(hourCount)
        return width >= columnWidth ? min(width, maxStretchedColumnWidth) : nil
    }

    /// The grid's height is fixed by its rows, so a GeometryReader can give it the available width on
    /// the first layout pass, with no measure-then-relayout flicker between scrolling and stretched.
    private var grid: some View {
        let rows = rows
        return GeometryReader { proxy in
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        Text(row.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: Self.labelWidth, height: Self.rowHeight, alignment: .leading)
                    }
                }
                let available = proxy.size.width - Self.labelWidth
                if let width = Self.stretchedColumnWidth(available: available, hourCount: night.hours.count) {
                    columns(width: width)
                } else {
                    ScrollView(.horizontal) {
                        columns(width: Self.columnWidth)
                    }
                }
            }
        }
        .frame(height: CGFloat(rows.count) * Self.rowHeight)
    }

    /// The hour columns side by side, each told whether its neighbours are framed.
    /// - Parameter width: Each column's width.
    /// - Returns: The columns.
    private func columns(width: CGFloat) -> some View {
        let hours = night.hours
        return HStack(alignment: .top, spacing: 0) {
            ForEach(hours.indices, id: \.self) { index in
                column(hours[index], width: width,
                       framedBefore: index > 0 && isScored(hours[index - 1]),
                       framedAfter: index < hours.count - 1 && isScored(hours[index + 1]))
            }
        }
    }

    /// Whether the user has set observation windows, which the grid then marks.
    private var hasObservationWindows: Bool { !settings.nightRating.windows.isEmpty }

    /// Whether the hour is in one of the observation windows (always, with none), in the place's own time
    /// as the scores are.
    /// - Parameter hour: The hour.
    /// - Returns: True when it is in a window.
    private func isInWindows(_ hour: HourForecast) -> Bool {
        settings.nightRating.isInWindows(hour.time, timeZone: night.window.timeZone)
    }

    /// Whether the hour is one a night score was computed from: in the planetary or deep-sky score's window
    /// (the same hours whose rating cells are highlighted).
    /// - Parameter hour: The hour.
    /// - Returns: True when it was scored.
    private func isScored(_ hour: HourForecast) -> Bool {
        isInScoreWindow(hour, night.planetary) || isInScoreWindow(hour, night.deepSky)
    }

    /// Whether an hour is in a score's best window (an all-Bad score has none worth showing).
    /// - Parameters:
    ///   - hour: The hour.
    ///   - score: The night score.
    /// - Returns: True when it is.
    private func isInScoreWindow(_ hour: HourForecast, _ score: NightScore) -> Bool {
        score.rating > .bad && score.window?.containsHour(hour.time) == true
    }

    /// One VoiceOver element per hour, read as a summary (which includes the seeing popover's arcseconds).
    /// The hours the scores were computed from are framed, one frame around each run of them. With observation
    /// windows, a bar runs along the top of the hours in them and the other hours are dimmed.
    /// - Parameters:
    ///   - hour: The hour.
    ///   - width: The column's width.
    ///   - framedBefore: Whether the hour before is framed (so this one has no leading edge).
    ///   - framedAfter: Whether the hour after is framed (so this one has no trailing edge).
    /// - Returns: The column.
    private func column(_ hour: HourForecast, width: CGFloat, framedBefore: Bool, framedAfter: Bool) -> some View {
        let inWindows = isInWindows(hour)
        let scored = isScored(hour)
        return VStack(spacing: 0) {
            ForEach(rows) { row in
                cell(row.kind, hour)
                    .frame(width: width, height: Self.rowHeight)
                    .opacity(fades(row.kind) ? 0.5 : 1)
            }
        }
        .background(twilightShade(hour.sunAltitude))
        .background { if scored { Color.white.opacity(0.06) } }
        .opacity(inWindows ? 1 : 0.35)
        .overlay(alignment: .top) {
            if hasObservationWindows && inWindows {
                Rectangle().fill(Color.accentColor).frame(height: 3)
            }
        }
        .overlay {
            if scored {
                ScoredFrame(leading: !framedBefore, trailing: !framedAfter)
                    .stroke(Color.white.opacity(0.85), lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: HourSummary.text(hour, timeZone: timeZone)))
        .accessibilityValue(
            scored
                ? Text("Used for the score", comment: "Accessibility: an hour the night's score was computed from")
                : hasObservationWindows && !inWindows
                    ? Text("Outside your observation windows", comment: "Accessibility: an hour the night's scores leave out")
                    : Text(verbatim: "")
        )
    }

    /// One cell of the grid.
    /// - Parameters:
    ///   - kind: The row.
    ///   - hour: The hour.
    /// - Returns: The cell.
    @ViewBuilder private func cell(_ kind: RowKind, _ hour: HourForecast) -> some View {
        switch kind {
        case .hour:
            Text(verbatim: Formatters.hour(hour.time, in: timeZone))
                .font(.caption.weight(.semibold).monospacedDigit())
        case .planetary:
            ratingCell(hour.planetary.rating, highlighted: night.planetary.rating > .bad && night.planetary.window?.containsHour(hour.time) == true)
        case .deepSky:
            ratingCell(hour.deepSky.rating, highlighted: night.deepSky.rating > .bad && night.deepSky.window?.containsHour(hour.time) == true)
        case .cloud:
            cloudCell(hour.weather.cloudCover)
        case .cloudLow:
            cloudCell(hour.weather.cloudCoverLow)
        case .cloudMid:
            cloudCell(hour.weather.cloudCoverMid)
        case .cloudHigh:
            cloudCell(hour.weather.cloudCoverHigh)
        case .seeing:
            seeingCell(hour)
        case .transparency:
            ratingCell(hour.transparency, highlighted: false)
        case .haze:
            HazeCell(aerosolOpticalDepth: hour.aerosolOpticalDepth)
        case .jetStream:
            numberCell(hour.seeing.jetStreamSpeed.map { Formatters.speedValue($0, unit: speedUnit) })
        case .wind:
            numberCell(Formatters.speedValue(hour.weather.windSpeed10m, unit: speedUnit))
        case .temperature:
            numberCell(Formatters.temperatureValue(hour.weather.temperature, unit: temperatureUnit))
        case .dewPoint:
            numberCell(Formatters.temperatureValue(hour.weather.dewPoint, unit: temperatureUnit))
        case .moonAltitude:
            numberCell(hour.moonAltitude > 0 ? Formatters.degrees(hour.moonAltitude) : nil)
        case .moonIllumination:
            numberCell(hour.moonAltitude > 0 ? Formatters.percent(hour.moonIllumination) : nil)
        case .dew:
            DewCell(dewRisk: hour.dewRisk)
        }
    }

    /// A rating cell: its colour, filled when the hour is in the score's best window.
    /// - Parameters:
    ///   - rating: The rating.
    ///   - highlighted: Whether the hour is in the best window.
    /// - Returns: The cell.
    private func ratingCell(_ rating: Rating, highlighted: Bool) -> some View {
        Text(rating.rawValue, format: .number)
            .font(.callout.weight(.semibold).monospacedDigit())
            .foregroundStyle(rating.color)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if highlighted {
                    RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.28))
                        .padding(1)
                }
            }
            .accessibilityLabel(Text(rating.label))
    }

    /// A cloud cell: the percentage, shaded by how much cloud there is.
    /// - Parameter percent: The cloud cover, %.
    /// - Returns: The cell.
    private func cloudCell(_ percent: Double) -> some View {
        Text(percent / 100, format: .percent.precision(.fractionLength(0)))
            .font(.caption2.monospacedDigit())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.32 * min(max(percent, 0), 100) / 100).padding(1))
    }

    /// The seeing cell: its rating, opening a popover with the arcsecond range.
    /// - Parameter hour: The hour.
    /// - Returns: The cell.
    private func seeingCell(_ hour: HourForecast) -> some View {
        let isPresented = Binding(
            get: { seeingPopoverHour == hour.time },
            set: { if !$0 { seeingPopoverHour = nil } }
        )
        return Button {
            seeingPopoverHour = hour.time
        } label: {
            ratingCell(hour.seeing.rating, highlighted: false)
        }
        .buttonStyle(.plain)
        .popover(isPresented: isPresented) {
            Text(verbatim: Formatters.arcseconds(hour.seeing.arcseconds))
                .font(.headline.monospacedDigit())
                .padding()
                .presentationCompactAdaptation(.popover)
        }
    }

    /// A number cell, or "–" without data.
    /// - Parameter text: The number, or nil.
    /// - Returns: The cell.
    private func numberCell(_ text: String?) -> some View {
        Text(verbatim: text ?? "–")
            .font(.caption.monospacedDigit())
            .foregroundStyle(text == nil ? .secondary : .primary)
    }

    /// Lighter columns while the Sun is above −18°, so twilight stands out from full dark.
    /// - Parameter sunAltitude: The Sun's altitude, degrees.
    /// - Returns: The column's background.
    private func twilightShade(_ sunAltitude: Double) -> Color {
        if sunAltitude >= -12 { return Color.blue.opacity(0.22) }
        if sunAltitude >= -18 { return Color.blue.opacity(0.11) }
        return .clear
    }

    /// Seeing-driven rows fade with seeing confidence; everything else with the night's confidence.
    /// - Parameter kind: The row.
    /// - Returns: True when the row's confidence is low.
    private func fades(_ kind: RowKind) -> Bool {
        switch kind {
        case .hour: false
        case .planetary, .seeing, .jetStream: night.seeingConfidence == .low
        default: night.confidence == .low
        }
    }

    // MARK: Legend

    /// What the grid's colours, frames, bars and symbols mean.
    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(
                    "Framed columns are the hours the scores were computed from; each score’s own hours are highlighted. Shaded columns are twilight.",
                    comment: "Night detail legend"
                )
            } icon: {
                RoundedRectangle(cornerRadius: 2).stroke(Color.white.opacity(0.85), lineWidth: 1.5).frame(width: 12, height: 12)
            }
            if hasObservationWindows {
                Label {
                    Text(
                        "The bar marks your observation windows. Dimmed hours are outside them and don’t count toward the scores.",
                        comment: "Night detail legend, shown when the user has set observation windows"
                    )
                } icon: {
                    RoundedRectangle(cornerRadius: 1).fill(Color.accentColor).frame(width: 14, height: 3)
                }
            }
            if settings.nightRating.ignoreTwilight {
                Text("Twilight hours don’t count toward the scores.", comment: "Night detail legend, shown when the user ignores twilight")
            }
            Text("Seeing is a forecast estimate. Tap a seeing value for its likely range in arcseconds.", comment: "Night detail legend")
            if night.hours.contains(where: \.dewRisk) {
                Label {
                    Text(
                        "Dew likely on optics: air near its dew point with light wind. Use a dew heater or shield.",
                        comment: "Night detail legend for the dew row, shown when any hour has a dew risk"
                    )
                } icon: {
                    DewSymbol()
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    // MARK: Rows

    /// The grid's rows.
    enum RowKind {
        /// The hour, both scores, the cloud layers, seeing, transparency and haze.
        case hour, planetary, deepSky, cloud, cloudLow, cloudMid, cloudHigh, seeing, transparency, haze
        /// The jet stream, wind, temperature, dew point, the Moon and dew on optics.
        case jetStream, wind, temperature, dewPoint, moonAltitude, moonIllumination, dew
    }

    /// A row of the grid and its label.
    struct Row: Identifiable {
        /// Which row.
        let kind: RowKind
        /// Its label.
        let title: String
        /// Rows are identified by their label.
        var id: String { title }
    }

    /// The rows, labelled in the chosen units.
    private var rows: [Row] { Self.rows(speedUnit: speedUnit, temperatureUnit: temperatureUnit) }

    /// The grid's rows in order.
    /// - Parameters:
    ///   - speedUnit: The wind-speed unit named in the labels.
    ///   - temperatureUnit: The temperature unit named in the labels.
    /// - Returns: The rows.
    static func rows(speedUnit: UnitSpeed, temperatureUnit: UnitTemperature) -> [Row] {
        let speed = Formatters.unitName(speedUnit)
        let temperature = Formatters.unitName(temperatureUnit)
        return [
            Row(kind: .hour, title: ""),
            Row(kind: .planetary, title: String(localized: NightScoreKind.planetary.name)),
            Row(kind: .deepSky, title: String(localized: NightScoreKind.deepSky.name)),
            Row(kind: .cloud, title: String(localized: "Cloud", comment: "Row: total cloud cover")),
            Row(kind: .cloudLow, title: String(localized: "Low cloud", comment: "Row: low cloud cover")),
            Row(kind: .cloudMid, title: String(localized: "Mid cloud", comment: "Row: mid-level cloud cover")),
            Row(kind: .cloudHigh, title: String(localized: "High cloud", comment: "Row: high cloud cover")),
            Row(kind: .seeing, title: String(localized: "Seeing", comment: "Row: seeing rating 1–5")),
            Row(kind: .transparency, title: String(localized: "Transparency", comment: "Row: transparency rating 1–5")),
            Row(kind: .haze, title: String(localized: "Haze (AOD)", comment: "Row: aerosol optical depth (smoke, dust, haze)")),
            Row(kind: .jetStream, title: String(localized: "Jet (\(speed))", comment: "Row: jet stream speed; argument is the unit")),
            Row(kind: .wind, title: String(localized: "Wind (\(speed))", comment: "Row: surface wind speed; argument is the unit")),
            Row(kind: .temperature, title: String(localized: "Temp (\(temperature))", comment: "Row: temperature; argument is the unit")),
            Row(kind: .dewPoint, title: String(localized: "Dew point (\(temperature))", comment: "Row: dew point; argument is the unit")),
            Row(kind: .moonAltitude, title: String(localized: "Moon alt.", comment: "Row: Moon altitude above the horizon")),
            Row(kind: .moonIllumination, title: String(localized: "Moon lit", comment: "Row: Moon illuminated fraction, when up")),
            Row(kind: .dew, title: String(localized: "Dew on optics", comment: "Row: hours when dew may form on optics")),
        ]
    }
}

/// An hour of the grid as one sentence for VoiceOver: "21:00: Planetary Good, Deep sky Fair, Cloud 20%, Seeing Good
/// ≈1.0–1.5″, Transparency Fair, Moon up, 45% lit, Dew on optics".
enum HourSummary {
    /// - Parameters:
    ///   - hour: The hour.
    ///   - timeZone: The zone its time is read in.
    ///   - locale: The display locale; the app's by default.
    /// - Returns: The sentence.
    static func text(_ hour: HourForecast, timeZone: TimeZone, locale: Locale = DisplayClock.shared.locale) -> String {
        /// A catalog string in the sentence's locale.
        /// - Parameter resource: The string.
        /// - Returns: Its text.
        func word(_ resource: LocalizedStringResource) -> String {
            var resource = resource
            resource.locale = locale
            return String(localized: resource)
        }
        let cloud = String(localized: "Cloud", locale: locale, comment: "Row: total cloud cover")
        let seeing = String(localized: "Seeing", locale: locale, comment: "Row: seeing rating 1–5")
        let transparency = String(localized: "Transparency", locale: locale, comment: "Row: transparency rating 1–5")
        var parts = [
            "\(word(NightScoreKind.planetary.name)) \(word(hour.planetary.rating.label))",
            "\(word(NightScoreKind.deepSky.name)) \(word(hour.deepSky.rating.label))",
            "\(cloud) \(Formatters.percent(hour.weather.cloudCover / 100, locale: locale))",
            "\(seeing) \(word(hour.seeing.rating.label)) \(Formatters.arcseconds(hour.seeing.arcseconds, locale: locale))",
            "\(transparency) \(word(hour.transparency.label))",
        ]
        if hour.moonAltitude > 0 {
            let lit = Formatters.percent(hour.moonIllumination, locale: locale)
            parts.append(String(localized: "Moon up, \(lit) lit", locale: locale,
                                comment: "VoiceOver, hourly grid: the Moon is above the horizon, and how much of it is lit"))
        }
        if hour.dewRisk {
            parts.append(String(localized: "Dew on optics", locale: locale, comment: "Row: hours when dew may form on optics"))
        }
        if hour.sunAltitude >= -18 {
            parts.append(String(localized: "Twilight", locale: locale,
                                comment: "VoiceOver, hourly grid: the Sun is less than 18° below the horizon this hour"))
        }
        let time = Formatters.time(hour.time, in: timeZone, locale: locale)
        return "\(time): " + parts.joined(separator: ", ")
    }
}

/// Hour membership.
private extension DateInterval {
    /// Whether the hour starting at `time` lies inside the interval.
    /// - Parameter time: The hour's start.
    /// - Returns: True when it is inside.
    func containsHour(_ time: Date) -> Bool { time >= start && time < end }
}

/// One column's part of the frame around a run of scored hours: its top and bottom edges, and its leading or
/// trailing edge where the run starts or ends.
struct ScoredFrame: Shape {
    /// Whether to draw the leading edge.
    var leading: Bool
    /// Whether to draw the trailing edge.
    var trailing: Bool

    /// The frame's edges in a column's rect.
    /// - Parameter rect: The column's rect.
    /// - Returns: The path.
    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: 0, dy: 0.75)
        let minX = leading ? r.minX + 0.75 : r.minX
        let maxX = trailing ? r.maxX - 0.75 : r.maxX
        var path = Path()
        path.move(to: CGPoint(x: minX, y: r.minY))
        path.addLine(to: CGPoint(x: maxX, y: r.minY))
        path.move(to: CGPoint(x: minX, y: r.maxY))
        path.addLine(to: CGPoint(x: maxX, y: r.maxY))
        if leading {
            path.move(to: CGPoint(x: minX, y: r.minY))
            path.addLine(to: CGPoint(x: minX, y: r.maxY))
        }
        if trailing {
            path.move(to: CGPoint(x: maxX, y: r.minY))
            path.addLine(to: CGPoint(x: maxX, y: r.maxY))
        }
        return path
    }
}

/// The dew row's cell: the dew symbol in hours when dew may form on optics. It is a view either way,
/// so the row keeps its height in every column.
struct DewCell: View {
    /// Whether dew may form this hour.
    let dewRisk: Bool

    /// The view's content.
    var body: some View {
        if dewRisk {
            DewSymbol()
                .accessibilityLabel(Text("Dew on optics", comment: "Row: hours when dew may form on optics"))
        } else {
            Color.clear
        }
    }
}

/// The haze row's cell: the hour's aerosol optical depth to one decimal place, or "–" without data,
/// shaded like the cloud rows once smoke or haze caps the deep-sky score. It always fills its row.
struct HazeCell: View {
    /// The hour's AOD, or nil.
    let aerosolOpticalDepth: Double?

    /// - Parameters:
    ///   - aod: The AOD, or nil.
    ///   - locale: The display locale; the current one by default.
    /// - Returns: The AOD to one decimal place, or nil.
    static func text(_ aod: Double?, locale: Locale = .current) -> String? {
        aod.map { Formatters.aerosolOpticalDepth($0, locale: locale) }
    }

    /// The white background's opacity, judged on the displayed (rounded) AOD as the caps are: none below the deep-sky Poor cap, the cloud rows' half-shade at
    /// it and their full shade from the Bad cap.
    /// - Parameter aod: The AOD, or nil.
    /// - Returns: The opacity.
    static func shade(_ aod: Double?) -> Double {
        guard let aod = aod.map(AerosolThresholds.displayed), aod >= AerosolThresholds.deepSkyPoor else { return 0 }
        return aod >= AerosolThresholds.deepSkyBad ? 0.32 : 0.16
    }

    /// The view's content.
    var body: some View {
        let text = Self.text(aerosolOpticalDepth)
        Text(verbatim: text ?? "–")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(text == nil ? .secondary : .primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(Self.shade(aerosolOpticalDepth)).padding(1))
    }
}

/// A muted blue drop, marking dew on optics in the grid and its legend.
struct DewSymbol: View {
    /// The view's content.
    var body: some View {
        Image(systemName: "drop.fill")
            .foregroundStyle(Color(red: 0.45, green: 0.62, blue: 0.85))
    }
}

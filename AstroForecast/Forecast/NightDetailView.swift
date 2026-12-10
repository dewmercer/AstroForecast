import AstroForecastKit
import SwiftUI

/// Hour-by-hour conditions from dusk to dawn, scrolling horizontally.
struct NightDetailView: View {
    let night: NightForecast
    let isTonight: Bool

    private let speedUnit = Formatters.defaultSpeedUnit()
    private let temperatureUnit = Formatters.defaultTemperatureUnit()
    @State private var seeingPopoverHour: Date?

    private static let labelWidth: CGFloat = 96
    private static let columnWidth: CGFloat = 44
    private static let rowHeight: CGFloat = 30

    private var timeZone: TimeZone { night.window.timeZone }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                header
                grid
                legend
            }
            .padding()
        }
        .navigationTitle(Text(verbatim: Formatters.nightTitle(night.window, isTonight: isTonight)))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: DarknessText.text(night.window, isTonight: isTonight))
                .foregroundStyle(.secondary)
            ScoreLine(kind: .planetary, score: night.planetary, confidence: night.seeingConfidence,
                      style: .full, timeZone: timeZone)
            ScoreLine(kind: .deepSky, score: night.deepSky, confidence: night.confidence,
                      style: .full, timeZone: timeZone)
            if night.isLowConfidence { LowConfidenceCaption() }
            if let zone = Formatters.zoneLabelIfDifferent(timeZone) {
                Text("Times are the place’s local time (\(zone)).", comment: "Shown when the place's time zone differs from the device's")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Grid

    private var grid: some View {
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
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(night.hours) { hour in
                        column(hour)
                    }
                }
            }
        }
    }

    private func column(_ hour: HourForecast) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                cell(row.kind, hour)
                    .frame(width: Self.columnWidth, height: Self.rowHeight)
                    .opacity(fades(row.kind) ? 0.5 : 1)
            }
        }
        .background(twilightShade(hour.sunAltitude))
    }

    @ViewBuilder private func cell(_ kind: RowKind, _ hour: HourForecast) -> some View {
        switch kind {
        case .hour:
            Text(verbatim: Formatters.hour(hour.time, in: timeZone))
                .font(.caption.weight(.semibold).monospacedDigit())
        case .planetary:
            ratingCell(hour.planetary.rating, highlighted: night.planetary.window?.containsHour(hour.time) == true)
        case .deepSky:
            ratingCell(hour.deepSky.rating, highlighted: night.deepSky.window?.containsHour(hour.time) == true)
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
        case .jetStream:
            numberCell(hour.seeing.jetStreamSpeed.map { Formatters.speedValue($0, unit: Formatters.jetStreamUnit) })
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
            if hour.dewRisk {
                Text(verbatim: "⚠")
                    .accessibilityLabel(Text("Dew risk", comment: "Row: hours when dew may form on optics"))
            }
        }
    }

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

    private func cloudCell(_ percent: Double) -> some View {
        Text(percent / 100, format: .percent.precision(.fractionLength(0)))
            .font(.caption2.monospacedDigit())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.32 * min(max(percent, 0), 100) / 100).padding(1))
    }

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

    private func numberCell(_ text: String?) -> some View {
        Text(verbatim: text ?? "–")
            .font(.caption.monospacedDigit())
            .foregroundStyle(text == nil ? .secondary : .primary)
    }

    /// Lighter columns while the Sun is above −18°, so twilight stands out from full dark.
    private func twilightShade(_ sunAltitude: Double) -> Color {
        if sunAltitude >= -12 { return Color.blue.opacity(0.22) }
        if sunAltitude >= -18 { return Color.blue.opacity(0.11) }
        return .clear
    }

    /// Seeing-driven rows fade with seeing confidence; everything else with the night's confidence.
    private func fades(_ kind: RowKind) -> Bool {
        switch kind {
        case .hour: false
        case .planetary, .seeing, .jetStream: night.seeingConfidence == .low
        default: night.confidence == .low
        }
    }

    // MARK: Legend

    private var legend: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Highlighted scores are each score’s best window. Shaded columns are twilight.", comment: "Night detail legend")
            Text("Seeing is a forecast estimate. Tap a seeing value for its likely range in arcseconds.", comment: "Night detail legend")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    // MARK: Rows

    private enum RowKind {
        case hour, planetary, deepSky, cloud, cloudLow, cloudMid, cloudHigh, seeing, transparency
        case jetStream, wind, temperature, dewPoint, moonAltitude, moonIllumination, dew
    }

    private struct Row: Identifiable {
        let kind: RowKind
        let title: String
        var id: String { title }
    }

    private var rows: [Row] {
        let speed = Formatters.unitName(speedUnit)
        let jetSpeed = Formatters.unitName(Formatters.jetStreamUnit)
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
            Row(kind: .jetStream, title: String(localized: "Jet (\(jetSpeed))", comment: "Row: jet stream speed; argument is the unit (always km/h)")),
            Row(kind: .wind, title: String(localized: "Wind (\(speed))", comment: "Row: surface wind speed; argument is the unit")),
            Row(kind: .temperature, title: String(localized: "Temp (\(temperature))", comment: "Row: temperature; argument is the unit")),
            Row(kind: .dewPoint, title: String(localized: "Dew point (\(temperature))", comment: "Row: dew point; argument is the unit")),
            Row(kind: .moonAltitude, title: String(localized: "Moon alt.", comment: "Row: Moon altitude above the horizon")),
            Row(kind: .moonIllumination, title: String(localized: "Moon lit", comment: "Row: Moon illuminated fraction, when up")),
            Row(kind: .dew, title: String(localized: "Dew risk", comment: "Row: hours when dew may form on optics")),
        ]
    }
}

private extension DateInterval {
    /// Whether the hour starting at `time` lies inside the interval.
    func containsHour(_ time: Date) -> Bool { time >= start && time < end }
}

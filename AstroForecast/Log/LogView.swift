import AstroForecastKit
import SwiftUI

/// The observing log: every session, newest first. A new entry starts from the night on screen.
struct LogView: View {
    let log: ObservingLogStore
    /// A new entry for the night on screen.
    let draft: () -> LogEntry
    @State private var editing: LogEntry?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if log.entries.isEmpty {
                    ContentUnavailableView {
                        Label {
                            Text("No observations yet", comment: "Observing log: empty")
                        } icon: {
                            Image(systemName: "book.closed")
                        }
                    } description: {
                        Text("Log a night to compare what you saw with the forecast. Your log syncs with iCloud.",
                             comment: "Observing log: shown while it is empty")
                    }
                } else {
                    list
                }
            }
            .navigationTitle(Text("Observing log", comment: "Title of the observing log"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text("Done", comment: "Button: close the observing log") }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { editing = draft() } label: {
                        Label {
                            Text("New entry", comment: "Button: add an entry to the observing log")
                        } icon: {
                            Image(systemName: "plus")
                        }
                    }
                }
            }
            .sheet(item: $editing) { entry in
                LogEntryEditor(entry: entry, isNew: !log.entries.contains { $0.id == entry.id }) { log.save($0) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 520)
        #endif
        .preferredColorScheme(.dark)
    }

    private var list: some View {
        List {
            let accuracy = LogAccuracy.compute(log.entries)
            if !accuracy.isEmpty {
                Section {
                    ForEach(accuracy, id: \.kind) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            let lines = LogText.accuracy(item)
                            Text(verbatim: lines[0]).font(.headline)
                            ForEach(lines.dropFirst(), id: \.self) { Text(verbatim: $0).font(.subheadline) }
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text("Forecast vs what you saw", comment: "Observing log: heading of the forecast's track record")
                }
            }
            ForEach(log.entries) { entry in
                Button { editing = entry } label: { LogRow(entry: entry) }
                    .buttonStyle(.plain)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button(role: .destructive) { log.delete(id: entry.id) } label: {
                            Label { Text("Delete", comment: "Button: delete a place") } icon: { Image(systemName: "trash") }
                        }
                    }
            }
            .onDelete { offsets in offsets.map { log.entries[$0].id }.forEach(log.delete) }
        }
    }
}

/// An entry in the list: when and where, then the sky as seen and as forecast, then the targets.
private struct LogRow: View {
    let entry: LogEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: LogText.date(entry.date)).font(.headline)
            if !entry.placeName.isEmpty {
                Text(verbatim: entry.placeName).foregroundStyle(.secondary)
            }
            if let seen = LogText.seen(entry) {
                Text(verbatim: seen).font(.subheadline)
            }
            if let forecast = LogText.forecast(entry) {
                Text(verbatim: forecast).font(.subheadline).foregroundStyle(.secondary)
            }
            if !entry.targets.isEmpty {
                Text(verbatim: entry.targets).font(.subheadline).lineLimit(2)
            }
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The log's lines, in the app's language and clock.
enum LogText {
    /// e.g. "Thu 10 Dec 2026, 18:05", on the device's zone.
    static func date(_ date: Date, locale: Locale = DisplayClock.shared.locale) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year().hour().minute().locale(locale))
    }

    /// "Seeing: Good · Transparency: Fair", or what was rated; nil when nothing was.
    static func seen(_ entry: LogEntry, locale: Locale = DisplayClock.shared.locale) -> String? {
        var parts: [String] = []
        if let seeing = entry.seeing {
            let rating = localized(seeing.label, locale)
            parts.append(String(localized: "Seeing: \(rating)", locale: locale, comment: "Observing log: the seeing as observed"))
        }
        if let transparency = entry.transparency {
            let rating = localized(transparency.label, locale)
            parts.append(String(localized: "Transparency: \(rating)", locale: locale,
                                comment: "Observing log: the transparency as observed"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "Forecast: Planetary Good · Deep sky Fair"; nil without a forecast.
    static func forecast(_ entry: LogEntry, locale: Locale = DisplayClock.shared.locale) -> String? {
        guard let planetary = entry.forecastPlanetary, let deepSky = entry.forecastDeepSky else { return nil }
        let p = localized(planetary.label, locale), d = localized(deepSky.label, locale)
        return String(localized: "Forecast: Planetary \(p) · Deep sky \(d)", locale: locale,
                      comment: "Observing log: the night's forecast when the entry was made")
    }

    /// "Planetary vs your seeing", "6 of 9 nights within one step", and, when the forecast leans one way, "The
    /// forecast ran high by 0.8 steps on average."
    static func accuracy(_ accuracy: LogAccuracy, locale: Locale = DisplayClock.shared.locale) -> [String] {
        var lines = [accuracy.kind == .planetary
            ? String(localized: "Planetary vs your seeing", locale: locale,
                     comment: "Observing log: the planetary forecast compared with the seeing you rated")
            : String(localized: "Deep sky vs your transparency", locale: locale,
                     comment: "Observing log: the deep-sky forecast compared with the transparency you rated")]
        let within = accuracy.withinOne, count = accuracy.count
        lines.append(String(localized: "\(within) of \(count) nights within one step", locale: locale,
                            comment: "Observing log: nights where the forecast was at most one rating off"))
        let steps = abs(accuracy.bias).formatted(.number.precision(.fractionLength(1)).locale(locale))
        if accuracy.runsHigh {
            lines.append(String(localized: "The forecast ran high by \(steps) steps on average.", locale: locale,
                                comment: "Observing log: the forecast rated nights better than you did"))
        } else if accuracy.runsLow {
            lines.append(String(localized: "The forecast ran low by \(steps) steps on average.", locale: locale,
                                comment: "Observing log: the forecast rated nights worse than you did"))
        }
        return lines
    }

    private static func localized(_ resource: LocalizedStringResource, _ locale: Locale) -> String {
        var resource = resource
        resource.locale = locale
        return String(localized: resource)
    }
}

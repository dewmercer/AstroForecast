// AstroForecast/Settings/ObservingSection.swift
//
// Purpose:
//   The Observing section of Settings: observation windows, ignore twilight and consecutive hours.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// The Settings section for how the user observes: up to two observation windows, whether twilight
/// counts, and how many hours in a row a night is scored by. Each edit writes `AppSettings.nightRating` once.
struct ObservingSection: View {
    /// The settings edited.
    let settings: AppSettings

    /// New windows: the evening, then the hours before dawn.
    private static let suggestedWindows = [
        ObservationWindow(startHour: 19, endHour: 24),
        ObservationWindow(startHour: 4, endHour: 6),
    ]

    /// The current observing options.
    private var options: NightRatingOptions { settings.nightRating }

    /// The view's content.
    var body: some View {
        Section {
            if options.windows.isEmpty {
                LabeledContent {
                    Text("All night", comment: "Observation windows: none set, so the whole night is rated")
                } label: {
                    Text("Observation windows", comment: "Setting: the spans of the night the user observes in")
                }
            }
            ForEach(options.windows.indices, id: \.self) { index in
                windowRow(index)
            }
            if options.windows.count < NightRatingOptions.maximumWindows {
                Button {
                    update { $0.windows.append(Self.suggestedWindows[$0.windows.count]) }
                } label: {
                    Text("Add observation window", comment: "Button: add a span of the night to rate")
                }
            }
            Toggle(isOn: binding(\.ignoreTwilight)) {
                Text("Ignore twilight", comment: "Toggle: leave twilight hours out of the night's scores")
            }
            LabeledContent {
                HStack {
                    Text(verbatim: options.consecutiveHours.formatted())
                        .monospacedDigit()
                    Stepper(value: binding(\.consecutiveHours), in: NightRatingOptions.consecutiveHoursRange) {
                        Text("Consecutive hours", comment: "Setting: how many hours in a row a night is scored by")
                    }
                    .labelsHidden()
                }
            } label: {
                Text("Consecutive hours", comment: "Setting: how many hours in a row a night is scored by")
            }
        } header: {
            Text("Observing", comment: "Settings section: when the user observes")
        } footer: {
            Text(
                "Nights are rated only within your windows, in each place’s own time, or all night without one. Ignoring twilight leaves out hours before full dark. With more than one consecutive hour, a night is rated by its best run of that many hours, and a window shorter than that is skipped.",
                comment: "Footer of the observing settings"
            )
        }
    }

    /// One window's row: its start and end pickers and a remove button.
    /// - Parameter index: The window's index.
    /// - Returns: The row.
    private func windowRow(_ index: Int) -> some View {
        HStack {
            Text("Window \(index + 1)", comment: "Label of an observation window row, e.g. 'Window 1'")
            Spacer()
            hourPicker(index, \.startHour, hours: 0...23,
                       label: Text("Start", comment: "Accessibility: when an observation window opens"))
            Text(verbatim: "–").foregroundStyle(.secondary)
            hourPicker(index, \.endHour, hours: 1...24,
                       label: Text("End", comment: "Accessibility: when an observation window closes"))
            Button(role: .destructive) {
                update { if $0.windows.indices.contains(index) { $0.windows.remove(at: index) } }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.red)
                    .accessibilityLabel(Text("Remove observation window", comment: "Accessibility: delete a window"))
            }
            .buttonStyle(.borderless)
        }
    }

    /// A menu picker for one of a window's hours.
    /// - Parameters:
    ///   - index: The window's index.
    ///   - keyPath: The hour edited (start or end).
    ///   - hours: The hours offered.
    ///   - label: The accessibility label.
    /// - Returns: The picker.
    private func hourPicker(
        _ index: Int, _ keyPath: WritableKeyPath<ObservationWindow, Int>, hours: ClosedRange<Int>, label: Text
    ) -> some View {
        Picker(selection: Binding(
            get: { options.windows.indices.contains(index) ? options.windows[index][keyPath: keyPath] : hours.lowerBound },
            set: { hour in update { if $0.windows.indices.contains(index) { $0.windows[index][keyPath: keyPath] = hour } } }
        )) {
            ForEach(Array(hours), id: \.self) { hour in
                Text(verbatim: Self.hourLabel(hour)).tag(hour)
            }
        } label: {
            label
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }

    /// The hour on the app's clock, e.g. "19:00" or "07:00 PM"; 24 reads as midnight.
    /// - Parameter hour: The hour, 0–24.
    /// - Returns: Its label.
    private static func hourLabel(_ hour: Int) -> String {
        let utc = TimeZone(identifier: "UTC")!
        return Formatters.time(Date(timeIntervalSince1970: TimeInterval(hour % 24) * 3600), in: utc)
    }

    /// A binding to one of the options, written with `update`.
    /// - Parameter keyPath: The option.
    /// - Returns: The binding.
    private func binding<Value>(_ keyPath: WritableKeyPath<NightRatingOptions, Value>) -> Binding<Value> {
        Binding(get: { options[keyPath: keyPath] }, set: { value in update { $0[keyPath: keyPath] = value } })
    }

    /// One write, so the options change (and alerts are withdrawn) once per edit.
    /// - Parameter change: The edit.
    private func update(_ change: (inout NightRatingOptions) -> Void) {
        var options = settings.nightRating
        change(&options)
        settings.nightRating = options
    }
}

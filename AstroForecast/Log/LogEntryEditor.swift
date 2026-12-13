// AstroForecast/Log/LogEntryEditor.swift
//
// Purpose:
//   The form for adding or editing an observing log entry: date, place, the observer's ratings,
//   targets and notes.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// Adds or edits a log entry.
struct LogEntryEditor: View {
    /// The entry being edited.
    @State var entry: LogEntry
    /// True when adding a new entry.
    let isNew: Bool
    /// Saves the edited entry.
    let save: (LogEntry) -> Void
    /// Closes the editor.
    @Environment(\.dismiss) private var dismiss

    /// The view's content.
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker(selection: $entry.date) {
                        Text("Date", comment: "Observing log: when the session took place")
                    }
                    .environment(\.locale, DisplayClock.shared.locale)
                    TextField(text: $entry.placeName) {
                        Text("Place", comment: "Observing log: where the session took place")
                    }
                }
                Section {
                    ratingPicker($entry.seeing) { Text("Seeing", comment: "Row: seeing rating 1–5") }
                    ratingPicker($entry.transparency) { Text("Transparency", comment: "Row: transparency rating 1–5") }
                } header: {
                    Text("How was the sky?", comment: "Observing log: section for the observer's own ratings")
                } footer: {
                    if let forecast = LogText.forecast(entry) { Text(verbatim: forecast) }
                }
                Section {
                    TextField(text: $entry.targets, axis: .vertical) {
                        Text("Targets", comment: "Observing log: what was observed, e.g. 'M42, Jupiter'")
                    }
                    .lineLimit(1...4)
                    TextField(text: $entry.notes, axis: .vertical) {
                        Text("Notes", comment: "Observing log: free notes")
                    }
                    .lineLimit(3...12)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew
                ? Text("New entry", comment: "Button: add an entry to the observing log")
                : Text("Edit entry", comment: "Title when editing an observing log entry"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Text("Cancel", comment: "Button: dismiss without saving") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        save(entry)
                        dismiss()
                    } label: {
                        Text("Save", comment: "Button: save an observing log entry")
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
        .preferredColorScheme(.dark)
    }

    /// A picker for an optional rating.
    /// - Parameters:
    ///   - rating: The rating.
    ///   - label: The picker's label.
    /// - Returns: The picker.
    private func ratingPicker(_ rating: Binding<Rating?>, label: () -> Text) -> some View {
        Picker(selection: rating) {
            Text("Not rated", comment: "Observing log: no rating given").tag(Rating?.none)
            ForEach(Rating.allCases.reversed(), id: \.self) { value in
                Text(value.label).tag(Rating?.some(value))
            }
        } label: {
            label()
        }
    }
}

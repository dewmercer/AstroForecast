// AstroForecast/Places/PlacesView.swift
//
// Purpose:
//   The places list: rename, reorder, delete and set the light pollution of saved places (automatic, or the
//   user's own Bortle class), with the current location shown read-only; Mac-style list editing on the Mac.
//
// Copyright (c) 2026 David Mercer
// SPDX-License-Identifier: MIT

import AstroForecastKit
import SwiftUI

/// The saved places: rename, reorder and delete. The current location is shown read-only.
/// On the Mac, a sheet with Mac list editing: select and press Delete, drag to reorder, double-click
/// (or the context menu) to rename.
struct PlacesView: View {
    /// The app's model.
    let model: AppModel
    #if os(macOS)
    /// The selected saved places, for the Delete key and the context menu.
    @State private var selection = Set<UUID>()
    #endif
    /// The place being renamed. Only the alert's buttons clear it, so the confirm action never races the binding.
    @State private var renameTarget: Place?
    /// The name typed in the rename alert.
    @State private var newName = ""
    /// Closes the list.
    @Environment(\.dismiss) private var dismiss

    /// The places.
    private var places: PlaceStore { model.places }
    /// True when Bortle classes are filled in automatically.
    private var autoFills: Bool { model.bortleAutoFill.isEnabled }

    /// The view's content.
    var body: some View {
        NavigationStack {
            list
            .overlay {
                if places.saved.isEmpty && places.current == nil {
                    ContentUnavailableView {
                        Label { Text("No places yet", comment: "Empty places list") } icon: { Image(systemName: "mappin.slash") }
                    }
                }
            }
            .navigationTitle(Text("Places", comment: "Title of the places list"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) {
                    if places.saved.count > 1 { EditButton() }
                }
                #endif
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text("Done", comment: "Button: close the places list") }
                }
            }
            .alert(
                Text("Rename place", comment: "Title of the rename alert"),
                isPresented: Binding(get: { renameTarget != nil }, set: { _ in })
            ) {
                TextField(text: $newName) { Text("Name", comment: "Placeholder of the place name field") }
                Button(role: .cancel) { renameTarget = nil } label: { Text("Cancel", comment: "Button: dismiss without saving") }
                Button {
                    let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let place = renameTarget, !trimmed.isEmpty { places.rename(id: place.id, to: trimmed) }
                    renameTarget = nil
                } label: { Text("Rename", comment: "Button: confirm renaming a place") }
            }
        }
        #if os(macOS)
        // About 420×480 in all: the sheet adds the Done bar (about 65 pt) below this.
        .frame(width: 420, height: 415)
        #endif
        .preferredColorScheme(.dark)
    }

    /// The list, with the platform's editing gestures.
    @ViewBuilder private var list: some View {
        #if os(iOS)
        List {
            currentSection
            Section {
                ForEach(places.saved) { place in
                    Button { beginRename(place) } label: { row(place) }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { delete(place) } label: { deleteLabel }
                        }
                        .contextMenu {
                            Button { beginRename(place) } label: { renameLabel }
                            bortleMenu(place)
                            Button(role: .destructive) { delete(place) } label: { deleteLabel }
                        }
                }
                .onMove { places.move(from: $0, to: $1) }
                .onDelete { offsets in offsets.map { places.saved[$0] }.forEach(delete) }
            } footer: {
                if !places.saved.isEmpty {
                    if autoFills {
                        Text("Light pollution (Bortle class) is estimated automatically and caps the deep-sky score. Touch and hold a place to choose your own class. Data: Jurij Stare, [lightpollutionmap.info](https://www.lightpollutionmap.info).", comment: "Footer under the saved places on iPhone and iPad when Bortle classes are filled in automatically; keep the name and the link")
                    } else {
                        Text("Touch and hold a place to set its light pollution (Bortle class), which caps the deep-sky score. Look it up on [lightpollutionmap.info](https://www.lightpollutionmap.info).", comment: "Footer under the saved places on iPhone and iPad; keep the link")
                    }
                }
            }
        }
        #else
        List(selection: $selection) {
            currentSection
            Section {
                ForEach(places.saved) { place in
                    row(place).tag(place.id)
                }
                .onMove { places.move(from: $0, to: $1) }
            } footer: {
                if !places.saved.isEmpty {
                    if autoFills {
                        Text("Light pollution (Bortle class) is estimated automatically and caps the deep-sky score. Control-click a place to choose your own class. Data: Jurij Stare, [lightpollutionmap.info](https://www.lightpollutionmap.info).", comment: "Footer under the saved places on the Mac when Bortle classes are filled in automatically; keep the name and the link")
                    } else {
                        Text("Control-click a place to set its light pollution (Bortle class), which caps the deep-sky score. Look it up on [lightpollutionmap.info](https://www.lightpollutionmap.info).", comment: "Footer under the saved places on the Mac; keep the link")
                    }
                }
            }
        }
        // Double-click (or Return) renames; the menu acts on the clicked row or the selection.
        .contextMenu(forSelectionType: UUID.self) { ids in
            if ids.count == 1, let place = savedPlace(ids.first) {
                Button { beginRename(place) } label: { renameLabel }
                bortleMenu(place)
            }
            if !ids.isEmpty {
                Button(role: .destructive) { deleteSaved(ids) } label: { deleteLabel }
            }
        } primaryAction: { ids in
            if ids.count == 1, let place = savedPlace(ids.first) { beginRename(place) }
        }
        .onDeleteCommand { deleteSaved(selection) }
        #endif
    }

    /// The current location's section, when there is one.
    @ViewBuilder private var currentSection: some View {
        if let current = places.current {
            Section {
                Label {
                    VStack(alignment: .leading) {
                        Text(verbatim: current.name)
                        if let bortle = current.bortle {
                            Text("Bortle \(bortle) (estimated)", comment: "A place's automatically estimated light pollution class, e.g. 'Bortle 5 (estimated)'")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: "location.fill")
                }
            } footer: {
                Text("Your current location can’t be renamed or removed.", comment: "Footer under the current location in the places list")
            }
        }
    }

    /// A place's row: its name, coordinate and Bortle class.
    /// - Parameter place: The place.
    /// - Returns: The row.
    private func row(_ place: Place) -> some View {
        VStack(alignment: .leading) {
            Text(verbatim: place.name).foregroundStyle(.primary)
            Group {
                if let bortle = place.bortle {
                    Text(verbatim: Formatters.coordinate(place.coordinate, format: model.settings.coordinateFormat))
                        + Text(verbatim: " · ")
                        + (place.bortleIsManual
                            ? Text("Bortle \(bortle)", comment: "A place's light pollution class, e.g. 'Bortle 5'")
                            : Text("Bortle \(bortle) (estimated)", comment: "A place's automatically estimated light pollution class, e.g. 'Bortle 5 (estimated)'"))
                } else {
                    Text(verbatim: Formatters.coordinate(place.coordinate, format: model.settings.coordinateFormat))
                }
            }
            .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    /// Chooses a saved place's Bortle class: automatic (when estimates are on, or one was made), none, or a class.
    /// - Parameter place: The saved place.
    /// - Returns: The menu.
    private func bortleMenu(_ place: Place) -> some View {
        let offersAutomatic = autoFills || place.estimatedBortle != nil
        return Picker(selection: Binding(
            get: { BortleChoice(place, offersAutomatic: offersAutomatic) },
            set: { choice in
                switch choice {
                case .automatic: places.useAutomaticBortle(id: place.id)
                case .notSet: places.setBortle(id: place.id, to: nil)
                case .bortle(let bortle): places.setBortle(id: place.id, to: bortle)
                }
            }
        )) {
            if offersAutomatic {
                if let estimate = place.estimatedBortle {
                    Text("Automatic (Bortle \(estimate))", comment: "Light pollution: use the estimated Bortle class, e.g. 'Automatic (Bortle 5)'")
                        .tag(BortleChoice.automatic)
                } else {
                    Text("Automatic", comment: "Light pollution: use the estimated Bortle class, not looked up yet")
                        .tag(BortleChoice.automatic)
                }
            }
            Text("Not set", comment: "Light pollution: no Bortle class chosen").tag(BortleChoice.notSet)
            ForEach(Place.bortleClasses, id: \.self) { bortle in
                Text(BortleText.label(bortle)).tag(BortleChoice.bortle(bortle))
            }
        } label: {
            Label {
                Text("Light pollution", comment: "Menu: choose a place's Bortle class")
            } icon: {
                Image(systemName: "lightbulb")
            }
        }
        .pickerStyle(.menu)
    }

    /// The Rename button's label.
    private var renameLabel: some View {
        Label { Text("Rename", comment: "Button: rename a place") } icon: { Image(systemName: "pencil") }
    }

    /// The Delete button's label.
    private var deleteLabel: some View {
        Label { Text("Delete", comment: "Button: delete a place") } icon: { Image(systemName: "trash") }
    }

    /// Opens the rename alert for a place.
    /// - Parameter place: The place.
    private func beginRename(_ place: Place) {
        newName = place.name
        renameTarget = place
    }

    /// Deletes a place, reloading the forecast if it was the one shown.
    /// - Parameter place: The place.
    private func delete(_ place: Place) {
        let wasSelected = model.forecast.selectedPlace?.id == place.id
        model.deletePlace(id: place.id)
        // The view model falls back to the default place; reload so the forecast follows.
        if wasSelected { Task { await model.forecast.load() } }
    }

    #if os(macOS)
    /// - Parameter id: An id, or nil.
    /// - Returns: The saved place with that id, or nil.
    private func savedPlace(_ id: UUID?) -> Place? {
        places.saved.first { $0.id == id }
    }

    /// Deletes the saved places among `ids`; the current location's id is ignored.
    /// - Parameter ids: The ids.
    private func deleteSaved(_ ids: Set<UUID>) {
        places.saved.filter { ids.contains($0.id) }.forEach(delete)
        selection.subtract(ids)
    }
    #endif
}

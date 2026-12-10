import AstroForecastKit
import SwiftUI

/// The saved places: rename, reorder and delete. The current location is shown read-only.
struct PlacesView: View {
    let model: AppModel
    /// The place being renamed. Only the alert's buttons clear it, so the confirm action never races the binding.
    @State private var renameTarget: Place?
    @State private var newName = ""
    @Environment(\.dismiss) private var dismiss

    private var places: PlaceStore { model.places }

    var body: some View {
        NavigationStack {
            List {
                if let current = places.current {
                    Section {
                        Label(current.name, systemImage: "location.fill")
                    } footer: {
                        Text("Your current location can’t be renamed or removed.", comment: "Footer under the current location in the places list")
                    }
                }
                Section {
                    ForEach(places.saved) { place in
                        Button { beginRename(place) } label: {
                            VStack(alignment: .leading) {
                                Text(verbatim: place.name).foregroundStyle(.primary)
                                Text(verbatim: Formatters.coordinate(place.coordinate, format: model.settings.coordinateFormat))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        #if os(iOS)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { delete(place) } label: {
                                Label { Text("Delete", comment: "Button: delete a place") } icon: { Image(systemName: "trash") }
                            }
                        }
                        #endif
                        .contextMenu {
                            Button { beginRename(place) } label: {
                                Label { Text("Rename", comment: "Button: rename a place") } icon: { Image(systemName: "pencil") }
                            }
                            Button(role: .destructive) { delete(place) } label: {
                                Label { Text("Delete", comment: "Button: delete a place") } icon: { Image(systemName: "trash") }
                            }
                        }
                    }
                    .onMove { places.move(from: $0, to: $1) }
                    .onDelete { offsets in offsets.map { places.saved[$0] }.forEach(delete) }
                }
            }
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
        .preferredColorScheme(.dark)
    }

    private func beginRename(_ place: Place) {
        newName = place.name
        renameTarget = place
    }

    private func delete(_ place: Place) {
        let wasSelected = model.forecast.selectedPlace?.id == place.id
        model.deletePlace(id: place.id)
        // The view model falls back to the default place; reload so the forecast follows.
        if wasSelected { Task { await model.forecast.load() } }
    }
}

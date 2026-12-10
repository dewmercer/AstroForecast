import AstroForecastKit
import SwiftUI

/// The saved places: rename, reorder and delete. The current location is shown read-only.
struct PlacesView: View {
    let model: AppModel
    @State private var renaming: Place?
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
                        VStack(alignment: .leading) {
                            Text(verbatim: place.name)
                            Text(verbatim: LocationProvider.formatted(place.coordinate))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { delete(place) } label: {
                                Label { Text("Delete", comment: "Button: delete a place") } icon: { Image(systemName: "trash") }
                            }
                            Button { beginRename(place) } label: {
                                Label { Text("Rename", comment: "Button: rename a place") } icon: { Image(systemName: "pencil") }
                            }
                            .tint(.blue)
                        }
                    }
                    .onMove { places.move(from: $0, to: $1) }
                    .onDelete { offsets in offsets.map { places.saved[$0] }.forEach(delete) }
                }
            }
            .environment(\.editMode, .constant(places.saved.count > 1 ? .active : .inactive))
            .overlay {
                if places.saved.isEmpty && places.current == nil {
                    ContentUnavailableView {
                        Label { Text("No places yet", comment: "Empty places list") } icon: { Image(systemName: "mappin.slash") }
                    }
                }
            }
            .navigationTitle(Text("Places", comment: "Title of the places list"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text("Done", comment: "Button: close the places list") }
                }
            }
            .alert(
                Text("Rename place", comment: "Title of the rename alert"),
                isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
            ) {
                TextField(text: $newName) { Text("Name", comment: "Placeholder of the place name field") }
                Button(role: .cancel) {} label: { Text("Cancel", comment: "Button: dismiss without saving") }
                Button {
                    let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let place = renaming, !trimmed.isEmpty { places.rename(id: place.id, to: trimmed) }
                } label: { Text("Rename", comment: "Button: confirm renaming a place") }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func beginRename(_ place: Place) {
        newName = place.name
        renaming = place
    }

    private func delete(_ place: Place) {
        let wasSelected = model.forecast.selectedPlace?.id == place.id
        places.delete(id: place.id)
        // The view model falls back to the default place; reload so the forecast follows.
        if wasSelected { Task { await model.forecast.load() } }
    }
}

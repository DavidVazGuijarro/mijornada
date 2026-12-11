#if os(iOS)
import SwiftUI
import MapKit
import CoreLocation

/// Bases y zonas de trabajo vigiladas. Una base es donde empiezas y acabas; una zona es el área
/// de trabajo que marca la empresa (se anota cuándo entras y sales de ella durante el turno).
struct PlacesView: View {
    @State private var places = WorkPlaces.load()
    @State private var editing: WorkPlace?
    @State private var isNew = false

    var body: some View {
        List {
            Section {
                if places.isEmpty {
                    Text("Aún no hay ningún lugar. Añade tu base o la zona de trabajo.")
                        .foregroundStyle(.secondary)
                }
                ForEach(places) { place in
                    Button {
                        isNew = false
                        editing = place
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name.isEmpty ? L("Sin nombre") : place.name)
                                .foregroundStyle(.primary)
                            HStack(spacing: 6) {
                                if place.isZone {
                                    Text("Zona de trabajo")
                                } else {
                                    Text("Base")
                                }
                                Text(radiusText(place))
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    places.remove(atOffsets: offsets)
                    persist()
                }
            } footer: {
                Text("Se pueden vigilar hasta 20 lugares. El sistema tarda uno o dos minutos en avisar y no es exacto en zonas pequeñas.")
            }
        }
        .navigationTitle("Bases y zonas")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isNew = true
                    editing = WorkPlace(name: "", lat: 0, lon: 0, radius: 150, isZone: false)
                } label: {
                    Label("Añadir lugar", systemImage: "plus")
                }
                .disabled(places.count >= WorkPlace.maxPlaces)
            }
        }
        .sheet(item: $editing) { place in
            PlaceEditor(place: place, isNew: isNew) { saved in
                if let index = places.firstIndex(where: { $0.id == saved.id }) {
                    places[index] = saved
                } else {
                    places.append(saved)
                }
                persist()
            }
        }
    }

    private func radiusText(_ place: WorkPlace) -> String {
        place.radius >= 1_000
            ? LF("%lld km", Int(place.radius / 1_000))
            : LF("%lld m", Int(place.radius))
    }

    private func persist() {
        WorkPlaces.save(places)
        GeofenceManager.shared.resumeIfNeeded()
    }
}

private struct PlaceEditor: View {
    @State var place: WorkPlace
    let isNew: Bool
    let onSave: (WorkPlace) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var hasLocation: Bool
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var message: String?

    init(place: WorkPlace, isNew: Bool, onSave: @escaping (WorkPlace) -> Void) {
        _place = State(initialValue: place)
        self.isNew = isNew
        self.onSave = onSave
        _hasLocation = State(initialValue: !isNew)
    }

    private var radiusRange: ClosedRange<Double> { place.isZone ? WorkPlace.zoneRadiusRange : WorkPlace.baseRadiusRange }
    private var radiusStep: Double { place.isZone ? 1_000 : 50 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre", text: $place.name)
                    Picker("Tipo", selection: $place.isZone) {
                        Text("Base").tag(false)
                        Text("Zona de trabajo").tag(true)
                    }
                    .onChange(of: place.isZone) {
                        place.radius = place.isZone ? 10_000 : 150
                    }
                    Stepper(value: $place.radius, in: radiusRange, step: radiusStep) {
                        LabeledContent("Radio", value: place.radius >= 1_000
                            ? LF("%lld km", Int(place.radius / 1_000))
                            : LF("%lld m", Int(place.radius)))
                    }
                } footer: {
                    if place.isZone {
                        Text("Zona de trabajo: el área que te marca la empresa. Solo se anotan tus entradas y salidas durante el turno.")
                    } else {
                        Text("Base: el sitio donde empiezas y acabas la jornada, por ejemplo donde recoges el coche.")
                    }
                }

                Section("Ubicación") {
                    Button {
                        GeofenceManager.shared.currentLocation { coordinate in
                            if let coordinate {
                                place.lat = coordinate.latitude
                                place.lon = coordinate.longitude
                                hasLocation = true
                                message = L("Ubicación guardada.")
                            } else {
                                message = L("No se pudo obtener tu ubicación. Revisa los permisos.")
                            }
                        }
                    } label: {
                        Label("Usar mi ubicación actual", systemImage: "location")
                    }

                    HStack {
                        TextField("Buscar una dirección", text: $query)
                            .submitLabel(.search)
                            .onSubmit { search() }
                        if searching { ProgressView() }
                    }
                    ForEach(results, id: \.self) { item in
                        Button {
                            let coordinate = item.placemark.coordinate
                            place.lat = coordinate.latitude
                            place.lon = coordinate.longitude
                            if place.name.isEmpty { place.name = item.name ?? "" }
                            hasLocation = true
                            results = []
                            message = L("Ubicación guardada.")
                        } label: {
                            VStack(alignment: .leading) {
                                Text(item.name ?? "").foregroundStyle(.primary)
                                if let subtitle = item.placemark.title {
                                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "Nuevo lugar" : "Editar lugar")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        if place.name.trimmingCharacters(in: .whitespaces).isEmpty {
                            place.name = place.isZone ? L("Zona de trabajo") : L("Base")
                        }
                        onSave(place)
                        dismiss()
                    }
                    .disabled(!hasLocation)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
            }
        }
    }

    private func search() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        Task {
            let response = try? await MKLocalSearch(request: request).start()
            results = Array((response?.mapItems ?? []).prefix(5))
            searching = false
            if results.isEmpty { message = L("No se encontró nada con esa búsqueda.") }
        }
    }
}
#endif

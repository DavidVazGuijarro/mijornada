import SwiftUI
import MapKit
import CoreLocation

/// Bases y zonas de trabajo vigiladas. Una base es donde empiezas y acabas; una zona es el área
/// de trabajo que marca la empresa (se anota cuándo entras y sales de ella durante el turno).
struct PlacesView: View {
    @State private var places = WorkPlaces.load()
    @State private var editing: WorkPlace?
    @State private var isNew = false
    @AppStorage(Prefs.preciseZoneTracking) private var preciseTracking = false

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
                                if place.hasPolygon {
                                    Text("Dibujada en el mapa")
                                } else {
                                    Text(radiusText(place))
                                }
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

            #if os(iOS)
            Section {
                Toggle("Seguimiento preciso durante el turno", isOn: $preciseTracking)
                    .onChange(of: preciseTracking) { GeofenceManager.shared.syncTracking() }
            } footer: {
                Text("Para zonas de trabajo dibujadas. Con un turno abierto, la ubicación se comprueba con frecuencia para anotar la hora de entrada y salida de la zona con más exactitud. Gasta más batería y necesita el permiso Siempre. Solo se guarda la hora de cada cruce, nunca tu recorrido.")
            }
            #else
            Section {
            } footer: {
                Text("Aquí puedes dibujar las zonas en un mapa grande. La vigilancia de entradas y salidas funciona en el iPhone: para llevar las zonas allí, exporta una copia de seguridad desde Ajustes e impórtala en el iPhone.")
            }
            #endif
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
        .mjSheet(item: $editing) { place in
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
        #if os(iOS)
        GeofenceManager.shared.resumeIfNeeded()
        #endif
    }
}

private struct PlaceEditor: View {
    @State var place: WorkPlace
    let isNew: Bool
    let onSave: (WorkPlace) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var hasLocation: Bool
    @State private var drawn: Bool
    @State private var showDraw = false
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var searching = false
    @State private var message: String?

    init(place: WorkPlace, isNew: Bool, onSave: @escaping (WorkPlace) -> Void) {
        _place = State(initialValue: place)
        self.isNew = isNew
        self.onSave = onSave
        _hasLocation = State(initialValue: !isNew)
        _drawn = State(initialValue: place.hasPolygon)
    }

    /// Forma dibujada en el mapa (vale para bases y zonas de trabajo).
    private var isDrawnZone: Bool { drawn }
    private var canSave: Bool { isDrawnZone ? place.hasPolygon : hasLocation }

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
                        if !place.hasPolygon { place.radius = place.isZone ? 10_000 : 150 }
                    }
                    Picker("Forma", selection: $drawn) {
                        Text("Círculo").tag(false)
                        Text("Dibujada en el mapa").tag(true)
                    }
                    .onChange(of: drawn) {
                        if !drawn { place.polygon = nil }
                    }
                    if !isDrawnZone {
                        Stepper(value: $place.radius, in: radiusRange, step: radiusStep) {
                            LabeledContent("Radio", value: place.radius >= 1_000
                                ? LF("%lld km", Int(place.radius / 1_000))
                                : LF("%lld m", Int(place.radius)))
                        }
                    }
                } footer: {
                    if place.isZone {
                        Text("Zona de trabajo: el área donde trabajas, por ejemplo la que te marca la empresa. Se anotan tus entradas y salidas durante el turno y el tiempo que pasas fuera de ella.")
                    } else {
                        Text("Base: el sitio donde empiezas y acabas la jornada, por ejemplo donde recoges el coche. Si un círculo toca una carretera, dibújala en el mapa para que pasar por la vía no cuente como entrar o salir. Si el parking es subterráneo, incluye en el dibujo la rampa de entrada: bajo tierra no hay GPS.")
                    }
                }

                if isDrawnZone {
                    Section {
                        if place.hasPolygon {
                            ZonePreviewMap(place: place)
                                .listRowInsets(EdgeInsets())
                            LabeledContent("Superficie aproximada", value: areaText)
                        }
                        Button {
                            showDraw = true
                        } label: {
                            Label(place.hasPolygon ? LocalizedStringKey("Editar el dibujo") : LocalizedStringKey("Dibujar la zona en el mapa"),
                                  systemImage: "scribble.variable")
                        }
                    } header: {
                        Text("Contorno de la zona")
                    } footer: {
                        Text("Puedes marcar los vértices tocando el mapa o dibujar el contorno con el dedo, y ver el mapa en satélite.")
                    }
                } else {
                Section("Ubicación") {
                    if hasLocation {
                        ZonePreviewMap(place: place)
                            .listRowInsets(EdgeInsets())
                    }
                    #if os(iOS)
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
                    #endif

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
            }
            .formStyle(.grouped)
            .zoneDrawCover(isPresented: $showDraw) {
                ZoneDrawView(
                    initial: place.polygon ?? [],
                    hint: hasLocation ? CLLocationCoordinate2D(latitude: place.lat, longitude: place.lon) : nil,
                    compact: !place.isZone
                ) { points in
                    place.setPolygon(points)
                    hasLocation = true
                }
            }
            .navigationTitle(isNew ? "Nuevo lugar" : "Editar lugar")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        if place.name.trimmingCharacters(in: .whitespaces).isEmpty {
                            place.name = place.isZone ? L("Zona de trabajo") : L("Base")
                        }
                        if !isDrawnZone { place.polygon = nil }
                        onSave(place)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
            }
        }
    }

    private var areaText: String {
        let km2 = ZoneGeometry.area(of: place.polygon ?? []) / 1_000_000
        return LF("%@ km²", km2.formatted(.number.precision(.fractionLength(km2 < 10 ? 1 : 0))))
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

extension View {
    /// Pantalla completa en iPhone; hoja grande en el Mac.
    @ViewBuilder
    func zoneDrawCover<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented) {
            content().frame(minWidth: 820, minHeight: 620)
        }
        #endif
    }
}

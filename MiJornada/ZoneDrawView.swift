import SwiftUI
import MapKit
import CoreLocation

/// Mapa para dibujar la zona de trabajo: tocando cada vértice o con el dedo a mano alzada.
struct ZoneDrawView: View {
    let initial: [ZonePoint]
    /// Dónde mirar al abrir si todavía no hay dibujo (por ejemplo, el centro de una zona circular).
    let hint: CLLocationCoordinate2D?
    /// Bases: sitios pequeños. El mapa se acerca mucho más al abrir y al buscar.
    var compact: Bool = false
    let onDone: ([ZonePoint]) -> Void

    @Environment(\.dismiss) private var dismiss

    private enum Mode: String, CaseIterable, Identifiable {
        case points, freehand
        var id: String { rawValue }
    }

    @State private var mode: Mode = .points
    @State private var points: [CLLocationCoordinate2D]
    @State private var stroke: [CLLocationCoordinate2D] = []
    @State private var position: MapCameraPosition
    @State private var satellite = false
    @State private var panning = false
    /// Vértice que se está arrastrando y dónde estaba en pantalla al empezar.
    @State private var dragIndex: Int?
    @State private var dragOrigin: CGPoint?
    @State private var query = ""
    @State private var searching = false
    @State private var message: String?

    init(initial: [ZonePoint], hint: CLLocationCoordinate2D?, compact: Bool = false, onDone: @escaping ([ZonePoint]) -> Void) {
        self.compact = compact
        self.initial = initial
        self.hint = hint
        self.onDone = onDone
        _points = State(initialValue: initial.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
        if initial.count >= 3 {
            _position = State(initialValue: .region(Self.region(fitting: initial)))
        } else if let hint, hint.latitude != 0 || hint.longitude != 0 {
            _position = State(initialValue: .region(MKCoordinateRegion(center: hint, latitudinalMeters: compact ? 500 : 20_000, longitudinalMeters: compact ? 500 : 20_000)))
        } else {
            _position = State(initialValue: .userLocation(fallback: .automatic))
        }
    }

    private var zonePoints: [ZonePoint] { points.map { ZonePoint(lat: $0.latitude, lon: $0.longitude) } }
    private var usable: Bool { ZoneGeometry.isUsable(zonePoints) }

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(position: $position) {
                    if points.count >= 3 {
                        MapPolygon(coordinates: points)
                            .foregroundStyle(Color.blue.opacity(0.2))
                            .stroke(Color.blue, lineWidth: 2)
                    } else if points.count == 2 {
                        MapPolyline(coordinates: points)
                            .stroke(Color.blue, lineWidth: 2)
                    }
                    ForEach(Array(points.enumerated()), id: \.offset) { index, coordinate in
                        Annotation("", coordinate: coordinate) {
                            // Cada vértice se puede arrastrar para afinar el contorno.
                            Circle()
                                .fill(Color.white)
                                .overlay(Circle().stroke(Color.blue, lineWidth: 2))
                                .frame(width: 16, height: 16)
                                .padding(8)
                                .contentShape(Circle())
                                .highPriorityGesture(
                                    DragGesture(minimumDistance: 2, coordinateSpace: .named("zoneMap"))
                                        .onChanged { value in
                                            // Se parte de donde estaba el punto y se suma lo arrastrado: así no salta
                                            // aunque el punto se mueva debajo del dedo.
                                            if dragIndex == nil {
                                                guard index < points.count,
                                                      let origin = proxy.convert(points[index], to: .named("zoneMap")) else { return }
                                                dragIndex = index
                                                dragOrigin = origin
                                            }
                                            guard dragIndex == index, let origin = dragOrigin, index < points.count,
                                                  let moved = proxy.convert(
                                                    CGPoint(x: origin.x + value.translation.width, y: origin.y + value.translation.height),
                                                    from: .named("zoneMap")) else { return }
                                            points[index] = moved
                                        }
                                        .onEnded { _ in
                                            dragIndex = nil
                                            dragOrigin = nil
                                        }
                                )
                        }
                    }
                    if stroke.count >= 2 {
                        MapPolyline(coordinates: stroke)
                            .stroke(Color.orange, lineWidth: 3)
                    }
                    UserAnnotation()
                }
                .coordinateSpace(name: "zoneMap")
                .mapInteractionModes(dragIndex == nil ? .all : [])
                .mapStyle(satellite ? .hybrid : .standard)
                .mapControls {
                    MapCompass()
                    MapUserLocationButton()
                }
                .onTapGesture(coordinateSpace: .local) { location in
                    guard mode == .points, points.count < WorkPlace.maxVertices,
                          let coordinate = proxy.convert(location, from: .local) else { return }
                    points.append(coordinate)
                }
                .overlay {
                    if mode == .freehand && !panning {
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        if let coordinate = proxy.convert(value.location, from: .local) {
                                            stroke.append(coordinate)
                                        }
                                    }
                                    .onEnded { _ in finishStroke() }
                            )
                    }
                }
            }
            .safeAreaInset(edge: .top) { searchBar }
            .safeAreaInset(edge: .bottom) { controls }
            .navigationTitle("Dibujar la zona")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Hecho") {
                        onDone(zonePoints)
                        dismiss()
                    }
                    .disabled(!usable)
                }
            }
        }
    }

    // MARK: - Piezas

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Buscar una ciudad o dirección", text: $query)
                .submitLabel(.search)
                .onSubmit { search() }
            if searching { ProgressView() }
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal)
        .padding(.top, 6)
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Text(helpText)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Picker("Cómo dibujar", selection: $mode) {
                Text("Por puntos").tag(Mode.points)
                Text("A mano alzada").tag(Mode.freehand)
            }
            .pickerStyle(.segmented)

            HStack(spacing: 10) {
                Button {
                    if !points.isEmpty { points.removeLast() }
                } label: {
                    Label("Deshacer", systemImage: "arrow.uturn.backward")
                }
                .disabled(points.isEmpty)

                Button(role: .destructive) {
                    points = []
                    stroke = []
                } label: {
                    Label("Borrar", systemImage: "trash")
                }
                .disabled(points.isEmpty)

                Spacer()

                if mode == .freehand {
                    Button {
                        panning.toggle()
                    } label: {
                        Label(panning ? LocalizedStringKey("Dibujar") : LocalizedStringKey("Mover mapa"), systemImage: panning ? "pencil.tip" : "hand.draw")
                    }
                }

                Button {
                    satellite.toggle()
                } label: {
                    Label(satellite ? LocalizedStringKey("Mapa") : LocalizedStringKey("Satélite"), systemImage: satellite ? "map" : "globe.europe.africa")
                }
            }
            .buttonStyle(.bordered)
            .labelStyle(.iconOnly)
        }
        .padding()
        .background(.regularMaterial)
    }

    private var helpText: String {
        if let message { return message }
        if mode == .points {
            return points.count < 3
                ? L("Toca el mapa para poner los vértices de tu zona (mínimo 3). Puedes arrastrarlos para afinar.")
                : (usable ? LF("%lld vértices. Sigue tocando para añadir más, arrastra los puntos para afinar o pulsa Hecho.", points.count) : L("La zona es demasiado pequeña."))
        }
        return panning
            ? L("Mueve el mapa y pulsa Dibujar para volver a trazar.")
            : L("Dibuja el contorno con el dedo. Al soltar se cierra la zona. Pulsa Mover mapa para desplazarte.")
    }

    // MARK: - Acciones

    private func finishStroke() {
        defer { stroke = [] }
        guard stroke.count >= 3 else { return }
        let traced = stroke.map { ZonePoint(lat: $0.latitude, lon: $0.longitude) }
        let reduced = ZoneGeometry.reduce(traced)
        guard reduced.count >= 3 else {
            message = L("El trazo es demasiado corto. Prueba otra vez.")
            return
        }
        message = nil
        points = reduced.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
    }

    private func search() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        Task {
            let response = try? await MKLocalSearch(request: request).start()
            searching = false
            if let item = response?.mapItems.first {
                let center = item.placemark.coordinate
                position = .region(MKCoordinateRegion(center: center, latitudinalMeters: compact ? 500 : 25_000, longitudinalMeters: compact ? 500 : 25_000))
                message = nil
            } else {
                message = L("No se encontró nada con esa búsqueda.")
            }
        }
    }

    static func region(fitting polygon: [ZonePoint]) -> MKCoordinateRegion {
        let lats = polygon.map(\.lat)
        let lons = polygon.map(\.lon)
        guard let minLat = lats.min(), let maxLat = lats.max(), let minLon = lons.min(), let maxLon = lons.max() else {
            return MKCoordinateRegion()
        }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(
                latitudeDelta: max(0.01, (maxLat - minLat) * 1.4),
                longitudeDelta: max(0.01, (maxLon - minLon) * 1.4)
            )
        )
    }
}

/// Vista previa (sin interacción) de una zona: su contorno o su círculo.
struct ZonePreviewMap: View {
    let place: WorkPlace

    var body: some View {
        Map(initialPosition: .region(region), interactionModes: []) {
            if let polygon = place.polygon, polygon.count >= 3 {
                MapPolygon(coordinates: polygon.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                    .foregroundStyle(Color.blue.opacity(0.2))
                    .stroke(Color.blue, lineWidth: 2)
            } else {
                MapCircle(center: CLLocationCoordinate2D(latitude: place.lat, longitude: place.lon), radius: place.radius)
                    .foregroundStyle(Color.blue.opacity(0.2))
                    .stroke(Color.blue, lineWidth: 2)
            }
        }
        .id("\(place.lat)-\(place.lon)-\(place.radius)-\(place.polygon?.count ?? 0)")
        .frame(height: 180)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .allowsHitTesting(false)
    }

    private var region: MKCoordinateRegion {
        if let polygon = place.polygon, polygon.count >= 3 {
            return ZoneDrawView.region(fitting: polygon)
        }
        let meters = max(place.radius * 2.6, 600)
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: place.lat, longitude: place.lon),
            latitudinalMeters: meters,
            longitudinalMeters: meters
        )
    }
}

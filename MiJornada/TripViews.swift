import SwiftUI
import SwiftData
import MapKit
import Charts

// MARK: - Fila de un viaje

struct TripRow: View {
    let trip: Trip
    var now: Date = Date()

    var body: some View {
        let info = trip.summary(now: now)
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("\(trip.start.formatted(date: .omitted, time: .shortened)) – \(trip.end.map { $0.formatted(date: .omitted, time: .shortened) } ?? L("en curso"))")
                    .monospacedDigit()
                Spacer()
                Text(TripFormat.distance(info.distance)).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Text(Fmt.hm(trip.end == nil ? now.timeIntervalSince(trip.start) : info.duration))
                if info.maxSpeed > 0 { Text(LF("máx. %@", TripFormat.speed(info.maxSpeed))) }
                if !info.stops.isEmpty { Text(LF("%d paradas", info.stops.count)) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if !trip.note.isEmpty {
                Text(trip.note).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Tarjeta de Hoy

/// Botón "Viaje en curso" / "Viaje finalizado" y los viajes de hoy.
struct TripSection: View {
    let isVehicle: Bool
    let isWorking: Bool

    @Environment(\.modelContext) private var context
    @Query private var recent: [Trip]
    @State private var selected: Trip?
    #if os(iOS)
    @ObservedObject private var recorder = TripRecorder.shared
    #endif

    init(isVehicle: Bool, isWorking: Bool) {
        self.isVehicle = isVehicle
        self.isWorking = isWorking
        let from = Date().addingTimeInterval(-36 * 3600)
        _recent = Query(filter: #Predicate<Trip> { $0.start >= from }, sort: \Trip.start, order: .reverse)
    }

    private var open: Trip? { recent.first { $0.end == nil } }

    var body: some View {
        if isVehicle || !recent.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Viajes")
                    .font(.headline)
                if let open {
                    liveCard(open)
                }
                if isWorking || open != nil {
                    Button {
                        if open == nil { ClockService.startTrip(context) } else { ClockService.finishTrip(context) }
                    } label: {
                        Label(open == nil ? LocalizedStringKey("Viaje en curso") : LocalizedStringKey("Viaje finalizado"),
                              systemImage: open == nil ? "location.north.line" : "flag.checkered")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(open == nil ? Color.accentColor : Color.green)
                    if open == nil {
                        Text("Pulsa Viaje en curso al empezar un servicio: se guarda el recorrido, la velocidad y las paradas, y ese rato cuenta como servicio activo.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(recent.filter { $0.end != nil }.prefix(5)) { trip in
                    Button { selected = trip } label: {
                        TripRow(trip: trip)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.1)))
            .mjSheet(item: $selected) { trip in
                TripDetailView(trip: trip)
            }
        }
    }

    @ViewBuilder
    private func liveCard(_ trip: Trip) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            HStack(alignment: .top, spacing: 16) {
                liveFigure(Fmt.hm(timeline.date.timeIntervalSince(trip.start)), "Tiempo")
                #if os(iOS)
                liveFigure(TripFormat.distance(recorder.liveDistance), "Distancia")
                liveFigure(TripFormat.speed(recorder.liveSpeed), "Velocidad")
                #endif
            }
            .frame(maxWidth: .infinity)
        }
        #if os(iOS)
        if let message = recorder.deniedMessage {
            Text(message).font(.caption).foregroundStyle(.orange)
        }
        #endif
    }

    private func liveFigure(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Detalle

struct TripDetailView: View {
    @Bindable var trip: Trip
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    private var points: [TripPoint] { TripStats.clean(trip.points) }

    var body: some View {
        let info = trip.summary()
        let samples = TripStats.speedSamples(points: trip.points)
        NavigationStack {
            Form {
                if points.count >= 2 {
                    Section {
                        TripMap(points: points, stops: info.stops)
                            .frame(height: 260)
                            .listRowInsets(EdgeInsets())
                    }
                } else {
                    Section {
                        Text("Este viaje no tiene recorrido guardado.")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Resumen") {
                    row("Inicio", trip.start.formatted(date: .abbreviated, time: .shortened))
                    if let end = trip.end { row("Fin", end.formatted(date: .omitted, time: .shortened)) }
                    row("Duración", Fmt.hm(info.duration))
                    row("Distancia", TripFormat.distance(info.distance))
                    row("Velocidad máxima", TripFormat.speed(info.maxSpeed))
                    row("Velocidad media en marcha", TripFormat.speed(info.movingAverageSpeed))
                    row("Velocidad media con paradas", TripFormat.speed(info.averageSpeed))
                    row("En marcha", Fmt.hm(info.movingTime))
                    row("Parado", Fmt.hm(info.stoppedTime))
                }

                if !samples.isEmpty {
                    Section("Velocidad") {
                        Chart(samples) { sample in
                            LineMark(x: .value("Hora", sample.date), y: .value("km/h", sample.kmh))
                        }
                        .chartYAxisLabel("km/h")
                        .frame(height: 160)
                    }
                }

                Section("Paradas") {
                    if info.stops.isEmpty {
                        Text("Sin paradas de un minuto o más.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(info.stops.indices, id: \.self) { index in
                        let stop = info.stops[index]
                        HStack {
                            Text("\(stop.start.formatted(date: .omitted, time: .shortened)) – \(stop.end.formatted(date: .omitted, time: .shortened))")
                                .monospacedDigit()
                            Spacer()
                            Text(Fmt.hm(stop.duration)).foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Nota") {
                    TextField("Nota", text: $trip.note, axis: .vertical)
                }

                Section {
                    Button("Eliminar", role: .destructive) { confirmDelete = true }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Viaje")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") {
                        try? context.save()
                        dismiss()
                    }
                }
            }
            .confirmationDialog("¿Eliminar este registro?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Eliminar", role: .destructive) {
                    context.delete(trip)
                    try? context.save()
                    ShiftSync.refresh(context)
                    dismiss()
                }
                Button("Cancelar", role: .cancel) {}
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 620)
        #endif
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

// MARK: - Mapa del recorrido

/// Tramo del recorrido con un color según la velocidad.
private struct SpeedLine: Identifiable {
    let id: Int
    let coordinates: [CLLocationCoordinate2D]
    let color: Color
}

struct TripMap: View {
    let points: [TripPoint]
    let stops: [TripStop]

    private static func color(for speed: Double) -> Color {
        let kmh = speed * 3.6
        if kmh < 30 { return .green }
        if kmh < 60 { return .yellow }
        if kmh < 90 { return .orange }
        return .red
    }

    /// Se agrupan los puntos seguidos con la misma franja de velocidad, para dibujar pocas líneas.
    private var lines: [SpeedLine] {
        var result: [SpeedLine] = []
        var current: [CLLocationCoordinate2D] = []
        var currentColor: Color = .green
        var currentBand = -1
        for (a, b) in zip(points, points.dropFirst()) {
            let dt = b.t - a.t
            guard dt > 0 else { continue }
            let distance = ZoneGeometry.distance(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
            let speed = b.speed >= 0 ? b.speed : distance / dt
            guard distance / dt <= TripStats.maxPlausibleSpeed else { continue }
            let kmh = speed * 3.6
            let band = kmh < 30 ? 0 : (kmh < 60 ? 1 : (kmh < 90 ? 2 : 3))
            let from = CLLocationCoordinate2D(latitude: a.lat, longitude: a.lon)
            let to = CLLocationCoordinate2D(latitude: b.lat, longitude: b.lon)
            if band != currentBand {
                if current.count >= 2 { result.append(SpeedLine(id: result.count, coordinates: current, color: currentColor)) }
                current = [from]
                currentBand = band
                currentColor = Self.color(for: speed)
            }
            current.append(to)
        }
        if current.count >= 2 { result.append(SpeedLine(id: result.count, coordinates: current, color: currentColor)) }
        return result
    }

    private var region: MKCoordinateRegion {
        let lats = points.map(\.lat)
        let lons = points.map(\.lon)
        let minLat = lats.min() ?? 0, maxLat = lats.max() ?? 0
        let minLon = lons.min() ?? 0, maxLon = lons.max() ?? 0
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(
                latitudeDelta: max((maxLat - minLat) * 1.4, 0.004),
                longitudeDelta: max((maxLon - minLon) * 1.4, 0.004)
            )
        )
    }

    var body: some View {
        Map(initialPosition: .region(region)) {
            ForEach(lines) { line in
                MapPolyline(coordinates: line.coordinates)
                    .stroke(line.color, lineWidth: 5)
            }
            if let first = points.first {
                Annotation("Inicio", coordinate: CLLocationCoordinate2D(latitude: first.lat, longitude: first.lon)) {
                    Image(systemName: "circle.fill").foregroundStyle(.green).font(.caption)
                }
            }
            if let last = points.last {
                Annotation("Fin", coordinate: CLLocationCoordinate2D(latitude: last.lat, longitude: last.lon)) {
                    Image(systemName: "flag.checkered").foregroundStyle(.primary)
                }
            }
            ForEach(stops.indices, id: \.self) { index in
                let stop = stops[index]
                Annotation("Parada", coordinate: CLLocationCoordinate2D(latitude: stop.lat, longitude: stop.lon)) {
                    Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
                }
            }
        }
        .mapStyle(.standard)
    }
}

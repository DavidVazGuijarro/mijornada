import Foundation

/// Un punto del recorrido de un viaje. Se guarda en un formato compacto: [tiempo, lat, lon, velocidad, precisión].
struct TripPoint: Codable, Equatable {
    /// Segundos desde la fecha de referencia de Apple.
    var t: Double
    var lat: Double
    var lon: Double
    /// Metros por segundo; negativa si el sistema no la da.
    var speed: Double
    /// Precisión horizontal en metros; negativa si no es válida.
    var acc: Double

    init(t: Double, lat: Double, lon: Double, speed: Double = -1, acc: Double = 10) {
        self.t = t
        self.lat = lat
        self.lon = lon
        self.speed = speed
        self.acc = acc
    }

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        t = try container.decode(Double.self)
        lat = try container.decode(Double.self)
        lon = try container.decode(Double.self)
        speed = try container.decode(Double.self)
        acc = try container.decode(Double.self)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(t)
        try container.encode(lat)
        try container.encode(lon)
        try container.encode(speed)
        try container.encode(acc)
    }

    var date: Date { Date(timeIntervalSinceReferenceDate: t) }

    /// Redondea para que el recorrido ocupe poco (0,1 s, unos 10 cm y 0,1 m/s).
    func rounded() -> TripPoint {
        TripPoint(
            t: (t * 10).rounded() / 10,
            lat: (lat * 1_000_000).rounded() / 1_000_000,
            lon: (lon * 1_000_000).rounded() / 1_000_000,
            speed: speed < 0 ? -1 : (speed * 10).rounded() / 10,
            acc: acc < 0 ? -1 : acc.rounded()
        )
    }
}

enum TripRoute {
    static func encode(_ points: [TripPoint]) -> Data {
        (try? JSONEncoder().encode(points)) ?? Data()
    }

    static func decode(_ data: Data) -> [TripPoint] {
        guard !data.isEmpty else { return [] }
        return (try? JSONDecoder().decode([TripPoint].self, from: data)) ?? []
    }
}

/// Una parada durante el viaje (velocidad casi nula durante un minuto o más).
struct TripStop: Equatable {
    var start: Date
    var end: Date
    var lat: Double
    var lon: Double

    var duration: TimeInterval { end.timeIntervalSince(start) }
}

struct TripSummary: Equatable {
    /// Metros recorridos.
    var distance: Double = 0
    /// Duración del viaje (de inicio a fin).
    var duration: TimeInterval = 0
    /// Tiempo en movimiento y parado, según los puntos guardados.
    var movingTime: TimeInterval = 0
    var stoppedTime: TimeInterval = 0
    /// Metros por segundo.
    var maxSpeed: Double = 0
    var stops: [TripStop] = []
    var pointCount = 0

    /// Velocidad media del viaje completo (con las paradas).
    var averageSpeed: Double { duration > 0 ? distance / duration : 0 }
    /// Velocidad media solo mientras te mueves.
    var movingAverageSpeed: Double { movingTime > 0 ? distance / movingTime : 0 }
}

struct SpeedSample: Identifiable, Equatable {
    var id: Int
    var date: Date
    var kmh: Double
}

/// Cálculos de un recorrido: distancia, velocidades y paradas. No dependen de ningún framework de ubicación.
enum TripStats {
    /// Por debajo de esta velocidad (m/s, unos 2,9 km/h) se considera que estás parado.
    static let stopSpeed = 0.8
    /// Una pausa se anota como parada a partir de este tiempo.
    static let minStop: TimeInterval = 60
    /// Por encima de esta velocidad (m/s, 252 km/h) el dato es un salto del GPS.
    static let maxPlausibleSpeed = 70.0
    static let maxAccuracy = 100.0

    static func clean(_ points: [TripPoint]) -> [TripPoint] {
        points.filter { $0.acc >= 0 && $0.acc <= maxAccuracy }.sorted { $0.t < $1.t }
    }

    private struct Segment {
        var distance: Double
        var dt: Double
        var speed: Double
        /// Velocidad que se da por buena en el punto final: la del sistema si la hay, y si no la calculada.
        var reported: Double
        var moving: Bool
    }

    private static func segment(_ a: TripPoint, _ b: TripPoint) -> Segment? {
        let dt = b.t - a.t
        guard dt > 0 else { return nil }
        let distance = ZoneGeometry.distance(lat1: a.lat, lon1: a.lon, lat2: b.lat, lon2: b.lon)
        let speed = distance / dt
        guard speed <= maxPlausibleSpeed else { return nil }   // salto del GPS
        let reported = b.speed >= 0 ? b.speed : speed
        // En movimiento: el desplazamiento lo confirma y el sistema no dice que estás quieto.
        let moving = speed >= stopSpeed && reported >= stopSpeed * 0.5
        return Segment(distance: distance, dt: dt, speed: speed, reported: min(reported, maxPlausibleSpeed), moving: moving)
    }

    static func summary(points raw: [TripPoint], start: Date, end: Date) -> TripSummary {
        let points = clean(raw)
        var result = TripSummary()
        result.duration = max(0, end.timeIntervalSince(start))
        result.pointCount = points.count
        guard points.count >= 2 else { return result }

        var stopStart: TripPoint?
        var stopEnd: Double = 0

        func flushStop() {
            guard let first = stopStart, stopEnd - first.t >= minStop else { stopStart = nil; return }
            result.stops.append(TripStop(
                start: Date(timeIntervalSinceReferenceDate: first.t),
                end: Date(timeIntervalSinceReferenceDate: stopEnd),
                lat: first.lat,
                lon: first.lon
            ))
            stopStart = nil
        }

        for (a, b) in zip(points, points.dropFirst()) {
            guard let seg = segment(a, b) else { continue }
            if seg.moving {
                flushStop()
                result.distance += seg.distance
                result.movingTime += min(seg.dt, 120)
                result.maxSpeed = max(result.maxSpeed, seg.reported)
            } else {
                result.stoppedTime += seg.dt
                if stopStart == nil { stopStart = a }
                stopEnd = b.t
            }
        }
        flushStop()
        return result
    }

    /// Velocidad a lo largo del viaje (km/h) para la gráfica, con como mucho `maxCount` muestras.
    static func speedSamples(points raw: [TripPoint], maxCount: Int = 300) -> [SpeedSample] {
        let points = clean(raw)
        guard points.count >= 2 else { return [] }
        var all: [SpeedSample] = []
        for (a, b) in zip(points, points.dropFirst()) {
            guard let seg = segment(a, b) else { continue }
            let value = seg.moving ? seg.reported : 0
            all.append(SpeedSample(id: all.count, date: b.date, kmh: value * 3.6))
        }
        guard all.count > maxCount else { return all }
        let step = Double(all.count) / Double(maxCount)
        return (0..<maxCount).map { index in
            let sample = all[min(all.count - 1, Int(Double(index) * step))]
            return SpeedSample(id: index, date: sample.date, kmh: sample.kmh)
        }
    }
}

enum TripFormat {
    static func distance(_ meters: Double) -> String {
        if meters < 1_000 { return "\(Int(meters.rounded())) m" }
        let km = meters / 1_000
        return km.formatted(.number.precision(.fractionLength(km < 10 ? 2 : 1))) + " km"
    }

    static func speed(_ metersPerSecond: Double) -> String {
        "\(Int((metersPerSecond * 3.6).rounded())) km/h"
    }
}

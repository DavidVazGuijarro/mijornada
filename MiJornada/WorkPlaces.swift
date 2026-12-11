import Foundation

/// Un lugar vigilado: una base (donde empiezas y acabas) o una zona de trabajo que marca la empresa.
struct WorkPlace: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var lat: Double
    var lon: Double
    /// Metros.
    var radius: Double
    var isZone: Bool
    /// Contorno dibujado en el mapa (zonas y bases). Si hay al menos 3 puntos manda sobre el radio;
    /// en ese caso `lat`, `lon` y `radius` describen el círculo que lo envuelve.
    var polygon: [ZonePoint]? = nil

    var hasPolygon: Bool { (polygon?.count ?? 0) >= 3 }

    static let maxVertices = 60
    static let maxPlaces = 20
    static let baseRadiusRange: ClosedRange<Double> = 100...500
    static let zoneRadiusRange: ClosedRange<Double> = 1_000...50_000
}

struct ZonePoint: Codable, Equatable, Hashable {
    var lat: Double
    var lon: Double
}

/// Geometría de las zonas. No depende de ningún framework de mapas, así que se prueba sin dispositivo.
enum ZoneGeometry {
    private static let earthRadius = 6_371_000.0

    /// Distancia en metros entre dos coordenadas (haversine).
    static func distance(lat1: Double, lon1: Double, lat2: Double, lon2: Double) -> Double {
        let toRad = Double.pi / 180
        let dLat = (lat2 - lat1) * toRad
        let dLon = (lon2 - lon1) * toRad
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * toRad) * cos(lat2 * toRad) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadius * asin(min(1, sqrt(a)))
    }

    /// ¿Está el punto dentro de la zona (contorno dibujado o círculo)?
    static func contains(_ place: WorkPlace, lat: Double, lon: Double) -> Bool {
        if let polygon = place.polygon, polygon.count >= 3 {
            return contains(polygon, lat: lat, lon: lon)
        }
        return distance(lat1: place.lat, lon1: place.lon, lat2: lat, lon2: lon) <= place.radius
    }

    /// Punto dentro de un polígono (regla par-impar).
    static func contains(_ polygon: [ZonePoint], lat: Double, lon: Double) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let a = polygon[i]
            let b = polygon[j]
            if (a.lat > lat) != (b.lat > lat),
               lon < (b.lon - a.lon) * (lat - a.lat) / (b.lat - a.lat) + a.lon {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    /// Centro del rectángulo que envuelve los puntos.
    static func center(of polygon: [ZonePoint]) -> ZonePoint {
        guard !polygon.isEmpty else { return ZonePoint(lat: 0, lon: 0) }
        let lats = polygon.map(\.lat)
        let lons = polygon.map(\.lon)
        return ZonePoint(lat: (lats.min()! + lats.max()!) / 2, lon: (lons.min()! + lons.max()!) / 2)
    }

    /// Radio en metros del círculo con ese centro que envuelve todos los puntos.
    static func radius(of polygon: [ZonePoint], around center: ZonePoint) -> Double {
        polygon.map { distance(lat1: center.lat, lon1: center.lon, lat2: $0.lat, lon2: $0.lon) }.max() ?? 0
    }

    /// Superficie aproximada en metros cuadrados.
    static func area(of polygon: [ZonePoint]) -> Double {
        guard polygon.count >= 3 else { return 0 }
        let origin = center(of: polygon)
        let points = polygon.map { project($0, origin: origin) }
        var sum = 0.0
        for index in points.indices {
            let next = points[(index + 1) % points.count]
            sum += points[index].x * next.y - next.x * points[index].y
        }
        return abs(sum) / 2
    }

    /// Un contorno sirve si tiene 3 puntos o más y encierra una superficie razonable (más de 400 m², como un
    /// aparcamiento pequeño; las zonas de trabajo son mucho mayores).
    static func isUsable(_ polygon: [ZonePoint]) -> Bool {
        polygon.count >= 3 && area(of: polygon) >= 400
    }

    /// Distancia en metros del punto al borde del contorno (aproximación plana, válida a escala de ciudad).
    static func edgeDistance(_ polygon: [ZonePoint], lat: Double, lon: Double) -> Double {
        guard polygon.count >= 2 else { return .infinity }
        let metersPerLat = 110_540.0
        let metersPerLon = 111_320.0 * cos(lat * .pi / 180)
        let flat = polygon.map { (x: ($0.lon - lon) * metersPerLon, y: ($0.lat - lat) * metersPerLat) }
        var best = Double.infinity
        for index in flat.indices {
            let a = flat[index]
            let b = flat[(index + 1) % flat.count]
            let dx = b.x - a.x, dy = b.y - a.y
            let lengthSquared = dx * dx + dy * dy
            let t = lengthSquared == 0 ? 0 : max(0, min(1, (-a.x * dx - a.y * dy) / lengthSquared))
            let px = a.x + t * dx, py = a.y + t * dy
            best = min(best, (px * px + py * py).squareRoot())
        }
        return best
    }

    /// Quita puntos que apenas cambian el contorno (Douglas-Peucker). El primero y el último se conservan.
    static func simplify(_ points: [ZonePoint], tolerance: Double) -> [ZonePoint] {
        guard points.count > 2 else { return points }
        let origin = center(of: points)
        let flat = points.map { project($0, origin: origin) }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true
        var stack = [(0, points.count - 1)]
        while let (first, last) = stack.popLast() {
            var maxDistance = 0.0
            var index = first
            for i in (first + 1)..<last {
                let d = perpendicular(flat[i], flat[first], flat[last])
                if d > maxDistance { maxDistance = d; index = i }
            }
            if maxDistance > tolerance {
                keep[index] = true
                stack.append((first, index))
                stack.append((index, last))
            }
        }
        return points.enumerated().filter { keep[$0.offset] }.map(\.element)
    }

    /// Simplifica un trazo cerrado hasta que quede con `maxCount` puntos como mucho.
    static func reduce(_ points: [ZonePoint], maxCount: Int = WorkPlace.maxVertices) -> [ZonePoint] {
        var tolerance = 15.0
        var result = simplify(points, tolerance: tolerance)
        while result.count > maxCount && tolerance < 20_000 {
            tolerance *= 1.5
            result = simplify(points, tolerance: tolerance)
        }
        // Si el último punto repite el primero (trazo cerrado), se quita.
        if result.count > 3, let first = result.first, let last = result.last,
           distance(lat1: first.lat, lon1: first.lon, lat2: last.lat, lon2: last.lon) < 10 {
            result.removeLast()
        }
        return result
    }

    private static func project(_ point: ZonePoint, origin: ZonePoint) -> (x: Double, y: Double) {
        let metersPerDegree = Double.pi / 180 * earthRadius
        return (
            (point.lon - origin.lon) * metersPerDegree * cos(origin.lat * Double.pi / 180),
            (point.lat - origin.lat) * metersPerDegree
        )
    }

    private static func perpendicular(_ p: (x: Double, y: Double), _ a: (x: Double, y: Double), _ b: (x: Double, y: Double)) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let length = (dx * dx + dy * dy).squareRoot()
        if length == 0 { return ((p.x - a.x) * (p.x - a.x) + (p.y - a.y) * (p.y - a.y)).squareRoot() }
        return abs(dy * p.x - dx * p.y + b.x * a.y - b.y * a.x) / length
    }
}

extension WorkPlace {
    /// Guarda un contorno y ajusta el círculo que lo envuelve (lo que usa el sistema para despertar la app).
    mutating func setPolygon(_ points: [ZonePoint]) {
        polygon = points
        let middle = ZoneGeometry.center(of: points)
        lat = middle.lat
        lon = middle.lon
        radius = ZoneGeometry.radius(of: points, around: middle)
    }
}

enum WorkPlaces {
    static let key = "workPlaces"

    static func load() -> [WorkPlace] {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: key), let list = try? JSONDecoder().decode([WorkPlace].self, from: data) {
            return list
        }
        // Migración: la versión anterior guardaba una sola ubicación.
        if defaults.object(forKey: Prefs.geoLat) != nil, defaults.object(forKey: Prefs.geoLon) != nil {
            let radius = defaults.object(forKey: Prefs.geoRadius) as? Double ?? 150
            let place = WorkPlace(
                name: L("Base"),
                lat: defaults.double(forKey: Prefs.geoLat),
                lon: defaults.double(forKey: Prefs.geoLon),
                radius: min(max(radius, 100), 500),
                isZone: false
            )
            save([place])
            return [place]
        }
        return []
    }

    static func save(_ places: [WorkPlace]) {
        if let data = try? JSONEncoder().encode(places) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

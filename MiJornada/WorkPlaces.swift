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

    static let maxPlaces = 20
    static let baseRadiusRange: ClosedRange<Double> = 100...500
    static let zoneRadiusRange: ClosedRange<Double> = 1_000...50_000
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

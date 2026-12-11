import Foundation

/// Listas de motivos que se ofrecen al abrir una incidencia o al explicar por qué saliste tarde de base.
/// Mientras no las edites se usan las de fábrica, que cambian de idioma con la app.
enum Presets {
    enum Kind {
        case incident
        case departure

        var key: String { self == .incident ? Prefs.incidentPresets : Prefs.departurePresets }
    }

    static func defaults(_ kind: Kind) -> [String] {
        switch kind {
        case .incident:
            return [
                L("Atasco"), L("Carga del vehículo"), L("Control policial"), L("Incidente con pasajero"),
                L("Avería"), L("Repostaje"), L("Accidente")
            ]
        case .departure:
            return [
                L("Vehículo en mal estado"), L("Cambio de vehículo"), L("Esperando documentación"),
                L("Limpieza del vehículo"), L("Retraso del turno anterior")
            ]
        }
    }

    static func list(_ kind: Kind) -> [String] {
        UserDefaults.standard.stringArray(forKey: kind.key) ?? defaults(kind)
    }

    static func save(_ list: [String], _ kind: Kind) {
        UserDefaults.standard.set(list, forKey: kind.key)
    }

    static func reset(_ kind: Kind) {
        UserDefaults.standard.removeObject(forKey: kind.key)
    }
}

import Foundation

/// Listas de motivos que se ofrecen al abrir una incidencia o al explicar por qué saliste tarde de base.
/// Mientras no las edites se usan las de fábrica, que cambian de idioma con la app.
enum Presets {
    enum Kind {
        case incident
        case departure
        case earlyStart

        var key: String {
            switch self {
            case .incident: return Prefs.incidentPresets
            case .departure: return Prefs.departurePresets
            case .earlyStart: return Prefs.earlyStartPresets
            }
        }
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
        case .earlyStart:
            return [
                L("Me lo han pedido"), L("Cambio de turno"), L("Servicio extra"),
                L("Jornada extra"), L("Cubrir a un compañero")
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

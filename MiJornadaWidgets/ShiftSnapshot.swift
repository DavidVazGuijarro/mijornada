import Foundation

enum AppGroup {
    /// Grupo de apps compartido con el widget. Hay que activarlo en Signing & Capabilities (app y widget).
    static let id = "group.es.davidvazguijarro.mijornada"
}

/// Estado del turno que lee el widget. La app lo actualiza cada vez que cambia algo.
/// Este archivo se comparte entre la app y la extensión del widget.
struct ShiftSnapshot: Codable, Equatable {
    var isWorking = false
    var start: Date?
    /// Segundos de descanso ya clasificados en este turno.
    var restSeconds: Double = 0
    var onIncident = false

    /// Instante desde el que corre el cronómetro de tiempo trabajado (descansos descontados).
    var workedAnchor: Date? { start?.addingTimeInterval(restSeconds) }
}

enum ShiftSnapshotStore {
    private static let key = "shiftSnapshot"
    private static var defaults: UserDefaults { UserDefaults(suiteName: AppGroup.id) ?? .standard }

    static func load() -> ShiftSnapshot {
        guard let data = defaults.data(forKey: key), let value = try? JSONDecoder().decode(ShiftSnapshot.self, from: data) else {
            return ShiftSnapshot()
        }
        return value
    }

    static func save(_ snapshot: ShiftSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: key)
        }
    }
}

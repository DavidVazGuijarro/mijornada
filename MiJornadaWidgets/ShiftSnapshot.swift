import Foundation

enum AppGroup {
    /// Grupo de apps compartido con el widget. Hay que activarlo en Signing & Capabilities (app y widget).
    static let id = "group.es.davidvazguijarro.mijornada"
}

/// Un día de los próximos turnos (para el widget de calendario).
struct UpcomingDay: Codable, Equatable, Identifiable {
    var date: Date
    /// "shift", "off", "vacation", "sick" o "holiday".
    var kind: String
    /// Minutos desde medianoche; -1 si no se ha configurado.
    var startMinutes: Int
    var endMinutes: Int
    var id: Date { date }
}

/// Estado del turno que leen los widgets, la actividad en vivo y el Apple Watch.
/// La app lo recalcula cada vez que cambia algo. Este archivo se comparte entre la app,
/// la extensión del widget y la app del reloj.
struct ShiftSnapshot: Codable, Equatable {
    var isWorking = false
    var start: Date?
    var plannedEnd: Date?

    /// Descanso ya cerrado en este turno, en segundos.
    var restClosed: Double = 0
    var onRest = false
    var restStart: Date?

    /// Incidencias ya cerradas en este turno, en segundos.
    var incidentClosed: Double = 0
    var onIncident = false
    var incidentStart: Date?

    /// Modo conductor: hay botones de base. `inBase` es el último movimiento de base conocido.
    var vehicleMode = false
    var inBase = false
    /// Acabada la jornada, no se puede iniciar otra hasta esta hora (la siguiente hora de inicio).
    var startLockedUntil: Date?

    func isStartLocked(at date: Date) -> Bool {
        guard !isWorking, let startLockedUntil else { return false }
        return startLockedUntil > date
    }

    var weekWorked: Double = 0
    var weekExpected: Double = 0
    var monthWorked: Double = 0
    var monthExpected: Double = 0
    /// Saldo del mes hasta hoy (trabajado menos esperado en los días ya cerrados).
    var monthBalance: Double = 0

    var upcoming: [UpcomingDay] = []

    // MARK: - Cronómetros (se usan con Text(date, style: .timer))

    /// Desde cuándo corre el tiempo trabajado (descansos descontados). Solo mientras se trabaja.
    var workedAnchor: Date? {
        guard isWorking, !onRest, let start else { return nil }
        return start.addingTimeInterval(restClosed)
    }

    /// Tiempo trabajado congelado mientras dura un descanso.
    var workedFrozen: TimeInterval? {
        guard isWorking, onRest, let start, let restStart else { return nil }
        return max(0, restStart.timeIntervalSince(start) - restClosed)
    }

    /// Cronómetro del descanso total del turno (corre mientras descansas).
    var restAnchor: Date? {
        guard onRest, let restStart else { return nil }
        return restStart.addingTimeInterval(-restClosed)
    }

    /// Cronómetro del tiempo total en incidencia (corre mientras hay una abierta).
    var incidentAnchor: Date? {
        guard onIncident, let incidentStart else { return nil }
        return incidentStart.addingTimeInterval(-incidentClosed)
    }

    /// Aplica una orden al estado sin esperar a la app, para que el widget responda al instante.
    mutating func apply(_ command: ShiftCommand) {
        let time = command.time
        switch command.kind {
        case .toggle:
            if isWorking { finish(at: time) } else if !isStartLocked(at: time) { begin(at: time) }
        case .finish:
            if isWorking { finish(at: time) }
        case .incident:
            guard isWorking, !onIncident else { return }
            onIncident = true
            incidentStart = time
        case .incidentEnd:
            closeIncident(at: time)
        case .rest:
            guard isWorking else { return }
            if onRest { closeRest(at: time) } else {
                onRest = true
                restStart = time
            }
        case .baseEnter:
            inBase = true
        case .baseLeave:
            inBase = false
        }
    }

    private mutating func begin(at time: Date) {
        isWorking = true
        start = time
        restClosed = 0
        onRest = false
        restStart = nil
        incidentClosed = 0
        onIncident = false
        incidentStart = nil
    }

    private mutating func finish(at time: Date) {
        closeRest(at: time)
        closeIncident(at: time)
        isWorking = false
        start = nil
        plannedEnd = nil
    }

    private mutating func closeRest(at time: Date) {
        if onRest, let restStart { restClosed += max(0, time.timeIntervalSince(restStart)) }
        onRest = false
        restStart = nil
    }

    private mutating func closeIncident(at time: Date) {
        if onIncident, let incidentStart { incidentClosed += max(0, time.timeIntervalSince(incidentStart)) }
        onIncident = false
        incidentStart = nil
    }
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

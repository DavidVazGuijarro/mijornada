import Foundation

/// Relojes del turno: cuánto has trabajado, descansado y estado en incidencias.
/// El tiempo en incidencia cuenta como tiempo trabajado. Las paradas sin clasificar
/// también cuentan como trabajado hasta que decidas si fueron descanso.
struct ShiftClocks: Equatable {
    var registered: TimeInterval = 0
    var rest: TimeInterval = 0
    var incident: TimeInterval = 0
    var pending: TimeInterval = 0

    var worked: TimeInterval { max(0, registered - rest) }

    static func compute(entries: [TimeEntry], stops: [Stop], incidents: [Incident], now: Date) -> ShiftClocks {
        var result = ShiftClocks()
        for entry in entries {
            let interval = DateInterval(start: entry.start, end: max(entry.end ?? now, entry.start))
            result.registered += interval.duration
            for stop in stops {
                let overlap = overlapSeconds(interval, start: stop.start, end: stop.end ?? now)
                switch stop.kind {
                case "rest": result.rest += overlap
                case "pending": result.pending += overlap
                default: break
                }
            }
            for incident in incidents {
                result.incident += overlapSeconds(interval, start: incident.start, end: incident.end ?? now)
            }
        }
        result.incident = min(result.incident, result.worked)
        return result
    }

    private static func overlapSeconds(_ interval: DateInterval, start: Date, end: Date) -> TimeInterval {
        let from = max(interval.start, start)
        let to = min(interval.end, max(end, start))
        return max(0, to.timeIntervalSince(from))
    }
}

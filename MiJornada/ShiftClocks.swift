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

/// Tras acabar una jornada no se puede iniciar otra hasta la siguiente hora de inicio configurada.
/// Aviso al iniciar jornada a mano fuera de horario: antes de la hora de inicio o en un día que no se trabaja.
enum EarlyStart: Equatable {
    case beforeStart(Date)
    case nonWorkingDay
    case markedDay(DayKind)

    /// `startMinutes`: hora de inicio configurada (nil si no hay). `mark`: tipo de día marcado hoy.
    static func check(now: Date, startMinutes: Int?, rules: WorkRules, mark: DayKind?, calendar: Calendar = .current) -> EarlyStart? {
        if let mark, mark != .extra { return .markedDay(mark) }
        let today = calendar.startOfDay(for: now)
        if mark == nil, !rules.isWorkingWeekday(calendar.component(.weekday, from: now)) { return .nonWorkingDay }
        if let minutes = startMinutes, minutes >= 0,
           let start = calendar.date(byAdding: .minute, value: minutes, to: today), now < start {
            return .beforeStart(start)
        }
        return nil
    }
}

enum StartLock {
    /// Primera hora de inicio (`minutes` desde medianoche) posterior al fin del último turno.
    static func nextStart(after end: Date, minutes: Int, calendar: Calendar = .current) -> Date? {
        var day = calendar.startOfDay(for: end)
        for _ in 0..<3 {
            if let candidate = calendar.date(byAdding: .minute, value: minutes, to: day), candidate > end {
                return candidate
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            day = next
        }
        return nil
    }
}

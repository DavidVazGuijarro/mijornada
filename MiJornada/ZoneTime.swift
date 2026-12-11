import Foundation

/// Tiempo fuera de la zona de trabajo durante el turno.
///
/// Algunas empresas (por ejemplo, las de VTC) no cuentan como trabajo el tiempo que estás fuera de la zona que
/// te marcan y sin un servicio activo. Aquí se mide siempre, y los servicios (que se anotan como paradas de
/// tipo "service") y los regresos a la zona (de tipo "return") se descuentan del tiempo fuera de zona porque ese
/// rato sí es trabajo. Si acabas un servicio y no marcas la vuelta a la zona, ese trayecto cuenta como fuera.
struct ZoneTimes: Equatable {
    /// Fuera de zona y sin servicio activo.
    var outside: TimeInterval = 0
    /// Fuera de zona pero con un servicio activo (cuenta como trabajo).
    var withService: TimeInterval = 0
}

enum ZoneTime {
    /// Una salida o una vuelta a la zona.
    struct Mark: Equatable {
        var time: Date
        var leaving: Bool
    }

    /// Tramos fuera de zona a partir de los movimientos de zona. Si sigues fuera, el tramo llega hasta `now`.
    static func periods(_ marks: [Mark], now: Date) -> [DateInterval] {
        var result: [DateInterval] = []
        var openStart: Date?
        for mark in marks.sorted(by: { $0.time < $1.time }) {
            if mark.leaving {
                if openStart == nil { openStart = mark.time }
            } else if let start = openStart {
                if mark.time > start { result.append(DateInterval(start: start, end: mark.time)) }
                openStart = nil
            }
        }
        if let start = openStart, now > start { result.append(DateInterval(start: start, end: now)) }
        return result
    }

    static func periods(_ events: [BaseEvent], now: Date) -> [DateInterval] {
        periods(events.filter(\.isZone).map { Mark(time: $0.time, leaving: $0.leaving) }, now: now)
    }

    /// Tramos que no cuentan como fuera de zona aunque estés fuera: servicios activos y regresos a la zona
    /// ("Vuelta a zona de trabajo"), fusionados. Uno en curso llega hasta `now`.
    static func serviceIntervals(_ stops: [Stop], now: Date) -> [DateInterval] {
        merge(stops.filter { $0.kind == "service" || $0.kind == "return" }.map { DateInterval(start: $0.start, end: max($0.end ?? now, $0.start)) })
    }

    /// Último movimiento de zona: `true` si estás fuera.
    static func isOutside(_ marks: [Mark]) -> Bool {
        marks.max(by: { $0.time < $1.time })?.leaving ?? false
    }

    static func merge(_ intervals: [DateInterval]) -> [DateInterval] {
        var merged: [DateInterval] = []
        for interval in intervals.filter({ $0.duration > 0 }).sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, interval.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    /// `base` sin los tramos de `cuts` (que deben venir fusionados y ordenados).
    static func subtract(_ base: DateInterval, _ cuts: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        var cursor = base.start
        for cut in cuts {
            if cut.end <= cursor { continue }
            if cut.start >= base.end { break }
            if cut.start > cursor { result.append(DateInterval(start: cursor, end: cut.start)) }
            cursor = max(cursor, cut.end)
        }
        if cursor < base.end { result.append(DateInterval(start: cursor, end: base.end)) }
        return result
    }

    /// Cuánto del tiempo contado del día (el de pago, sin descansos fichados) cae fuera de zona.
    static func figures(
        day: Date,
        entries: [TimeEntry],
        rules: WorkRules,
        rests: [Stop] = [],
        outside: [DateInterval],
        services: [DateInterval],
        now: Date,
        calendar: Calendar = .current
    ) -> ZoneTimes {
        guard !entries.isEmpty, !outside.isEmpty else { return ZoneTimes() }
        let previousDay = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        let paidWindows = [previousDay, day].compactMap { rules.paidWindow(startingOn: $0, calendar: calendar) }
        let restIntervals = rules.breakCountsAsWork ? [] : Calc.mergedRests(rests, now: now)
        let mergedOutside = merge(outside)
        let mergedServices = merge(services)

        var result = ZoneTimes()
        for entry in entries.sorted(by: { $0.start < $1.start }) {
            let end = entry.end ?? now
            guard end > entry.start else { continue }
            let interval = DateInterval(start: entry.start, end: end)
            var counted: [DateInterval] = [interval]
            if rules.hasPaidWindow {
                counted = paidWindows.compactMap { window in
                    let from = max(window.start, interval.start)
                    let to = min(window.end, interval.end)
                    return to > from ? DateInterval(start: from, end: to) : nil
                }
            }
            for piece in counted {
                for segment in subtract(piece, restIntervals) {
                    for away in mergedOutside {
                        guard let cut = segment.intersection(with: away), cut.duration > 0 else { continue }
                        let serviced = mergedServices.reduce(0) { $0 + overlapSeconds(cut, $1) }
                        result.withService += serviced
                        result.outside += cut.duration - serviced
                    }
                }
            }
        }
        return result
    }
}

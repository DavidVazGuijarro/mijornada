import Foundation
import SwiftData
import WidgetKit

/// Mantiene al día los widgets, la actividad en vivo y el reloj con el estado del turno.
@MainActor
enum ShiftSync {
    static func refresh(_ context: ModelContext) {
        let now = Date()
        let calendar = Calendar.current
        let rules = currentRules()
        var snapshot = ShiftSnapshot()
        snapshot.vehicleMode = PlaceEvents.isVehicleMode
        snapshot.inBase = ClockService.isInBase(context)
        snapshot.startLockedUntil = ClockService.startLockedUntil(context, now: now)

        // Turno en curso
        if let open = ClockService.openEntries(context).min(by: { $0.start < $1.start }) {
            let start = open.start
            let stops = (try? context.fetch(FetchDescriptor<Stop>(predicate: #Predicate { $0.start >= start }))) ?? []
            let incidents = (try? context.fetch(FetchDescriptor<Incident>(predicate: #Predicate { $0.start >= start || $0.end == nil }))) ?? []
            let closedRests = stops.filter { $0.end != nil && $0.kind == "rest" }
            let closedIncidents = incidents.filter { $0.end != nil }
            let closed = ShiftClocks.compute(entries: [open], stops: closedRests, incidents: closedIncidents, now: now)
            let openRest = stops.first { $0.end == nil && $0.kind == "rest" }
            let openIncident = incidents.first { $0.end == nil }
            snapshot.isWorking = true
            snapshot.start = start
            snapshot.plannedEnd = ClockService.plannedEnd(after: start)
            snapshot.restClosed = closed.rest
            snapshot.onRest = openRest != nil
            snapshot.restStart = openRest?.start
            snapshot.incidentClosed = closed.incident
            snapshot.onIncident = openIncident != nil
            snapshot.incidentStart = openIncident?.start
        }

        // Semana y mes
        let entries = (try? context.fetch(FetchDescriptor<TimeEntry>())) ?? []
        let marks = (try? context.fetch(FetchDescriptor<DayMark>())) ?? []
        let rests = (try? context.fetch(FetchDescriptor<Stop>(predicate: #Predicate { $0.kind == "rest" }))) ?? []
        if let week = calendar.dateInterval(of: .weekOfYear, for: now) {
            let last = calendar.date(byAdding: .day, value: -1, to: week.end) ?? week.end
            let days = Calc.summaries(from: week.start, to: last, entries: entries, marks: marks, rules: rules, rests: rests, now: now, calendar: calendar)
            snapshot.weekWorked = days.reduce(0) { $0 + $1.worked }
            snapshot.weekExpected = days.reduce(0) { $0 + $1.expected }
        }
        if let month = calendar.dateInterval(of: .month, for: now) {
            let last = calendar.date(byAdding: .day, value: -1, to: month.end) ?? month.end
            let days = Calc.summaries(from: month.start, to: last, entries: entries, marks: marks, rules: rules, rests: rests, now: now, calendar: calendar)
            snapshot.monthWorked = days.reduce(0) { $0 + $1.worked }
            snapshot.monthExpected = days.reduce(0) { $0 + $1.expected }
            snapshot.monthBalance = Calc.totals(days, now: now, calendar: calendar).balance
        }

        // Próximos turnos (siete días desde hoy)
        let defaults = UserDefaults.standard
        let shiftStart = defaults.object(forKey: Prefs.shiftStart) as? Int ?? -1
        let shiftEnd = defaults.object(forKey: Prefs.shiftEnd) as? Int ?? -1
        let today = calendar.startOfDay(for: now)
        var markByDay: [Date: DayKind] = [:]
        for mark in marks { markByDay[calendar.startOfDay(for: mark.day)] = mark.kind }
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let kind: String
            if let mark = markByDay[day] {
                kind = mark.rawValue
            } else if rules.isWorkingWeekday(calendar.component(.weekday, from: day)) {
                kind = "shift"
            } else {
                kind = "off"
            }
            snapshot.upcoming.append(UpcomingDay(date: day, kind: kind, startMinutes: shiftStart, endMinutes: shiftEnd))
        }

        ShiftSnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        #if os(iOS)
        LiveShift.sync(snapshot, allowStart: true)
        WatchBridge.shared.push(snapshot)
        GeofenceManager.shared.syncTracking()
        #endif
    }

    /// Las reglas de jornada guardadas en los ajustes (lo mismo que lee RulesReader en las pantallas).
    static func currentRules() -> WorkRules {
        let defaults = UserDefaults.standard
        return WorkRules(
            dailyHours: defaults.object(forKey: Prefs.dailyHours) as? Double ?? 8,
            mask: defaults.object(forKey: Prefs.workingMask) as? Int ?? WorkRules.defaultMask,
            nightStartMinutes: defaults.object(forKey: Prefs.nightStart) as? Int ?? 22 * 60,
            nightEndMinutes: defaults.object(forKey: Prefs.nightEnd) as? Int ?? 6 * 60,
            paidFromMinutes: defaults.object(forKey: Prefs.paidFrom) as? Int ?? -1,
            paidToMinutes: defaults.object(forKey: Prefs.paidTo) as? Int ?? -1,
            breakMinutes: defaults.object(forKey: Prefs.breakMinutes) as? Int ?? 0,
            breakCountsAsWork: defaults.object(forKey: Prefs.breakCounts) as? Bool ?? false
        )
    }
}

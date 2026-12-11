import Foundation
import SwiftData

/// Resumen que sale al terminar la jornada: lo pagado, lo registrado y lo nocturno, para poder comprobarlo al momento.
@MainActor
enum ShiftSummary {
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Prefs.shiftSummary) as? Bool ?? true
    }

    /// `firstStart` es el inicio del turno que se acaba de cerrar.
    static func notify(_ context: ModelContext, firstStart: Date, end: Date) {
        guard isEnabled else { return }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: firstStart)
        let dayEnd = day.addingTimeInterval(36 * 3600)
        let entries = ((try? context.fetch(FetchDescriptor<TimeEntry>())) ?? [])
            .filter { calendar.startOfDay(for: $0.start) == day }
        guard !entries.isEmpty else { return }
        let stops = ((try? context.fetch(FetchDescriptor<Stop>())) ?? [])
            .filter { $0.start >= day && $0.start < dayEnd }
        let trips = ((try? context.fetch(FetchDescriptor<Trip>())) ?? [])
            .filter { $0.start >= day && $0.start < dayEnd }
        let rests = stops.filter { $0.kind == "rest" }
        let services = stops.filter { $0.kind == "service" }

        let figures = Calc.dayFigures(day: day, entries: entries, rules: ShiftSync.currentRules(), rests: rests, now: end, calendar: calendar)
        var lines = [LF("Pagadas %@ · registradas %@", Fmt.hm(figures.worked), Fmt.hm(figures.registered))]
        if figures.night > 0 { lines.append(LF("Nocturnas %@", Fmt.hm(figures.night))) }
        if !rests.isEmpty {
            let total = rests.reduce(0.0) { $0 + (($1.end ?? end).timeIntervalSince($1.start)) }
            lines.append(LF("Descansos %@", Fmt.hm(total)))
        }
        if !services.isEmpty || !trips.isEmpty {
            lines.append(LF("%lld servicios · %lld viajes", services.count, trips.count))
        }
        NotificationCoordinator.post(
            id: "shift-summary",
            title: L("Jornada terminada"),
            body: lines.joined(separator: "\n"),
            category: "SHIFT_SUMMARY",
            userInfo: ["time": end.timeIntervalSince1970]
        )
    }
}

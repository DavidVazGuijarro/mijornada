import Foundation
import SwiftData

/// Contenedor de datos compartido: lo usan la app, los atajos, las notificaciones y la ubicación
/// (que pueden despertar la app en segundo plano sin pasar por ninguna pantalla).
enum AppContainer {
    static let schema = Schema([TimeEntry.self, DayMark.self, Payslip.self, Incident.self, BaseEvent.self])

    static let shared: ModelContainer = {
        // La sincronización con iCloud es una ventaja Pro. Se decide al arrancar,
        // así que tras comprar Pro hace falta reiniciar la app para activarla.
        let wantsSync = UserDefaults.standard.bool(forKey: Prefs.isProCached)
        if wantsSync {
            let cloud = ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)
            if let container = try? ModelContainer(for: schema, configurations: [cloud]) {
                return container
            }
            // Si iCloud no está disponible, se sigue en local sin perder datos.
        }
        let local = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: [local])
        } catch {
            fatalError("No se pudo crear la base de datos: \(error)")
        }
    }()
}

/// Fichar entrada y salida desde cualquier sitio (botón, atajo, notificación o ubicación).
@MainActor
enum ClockService {
    static func openEntries(_ context: ModelContext) -> [TimeEntry] {
        let descriptor = FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.end == nil })
        return (try? context.fetch(descriptor)) ?? []
    }

    static func openIncidents(_ context: ModelContext) -> [Incident] {
        let descriptor = FetchDescriptor<Incident>(predicate: #Predicate { $0.end == nil })
        return (try? context.fetch(descriptor)) ?? []
    }

    /// Anota una salida de base o una vuelta a ella.
    static func logBaseEvent(_ context: ModelContext, leaving: Bool, at date: Date = Date()) {
        context.insert(BaseEvent(time: date, leaving: leaving))
        try? context.save()
    }

    /// Hora prevista de fin para un turno que empezó en `start` (siguiente hora de fin de turno).
    static func plannedEnd(after start: Date) -> Date? {
        let defaults = UserDefaults.standard
        guard let minutes = defaults.object(forKey: Prefs.shiftEnd) as? Int, minutes >= 0 else { return nil }
        let calendar = Calendar.current
        guard let sameDay = calendar.date(byAdding: .minute, value: minutes, to: calendar.startOfDay(for: start)) else { return nil }
        return sameDay > start ? sameDay : calendar.date(byAdding: .day, value: 1, to: sameDay)
    }

    /// Ficha la entrada si no hay ya un turno abierto. Devuelve el tramo creado.
    @discardableResult
    static func clockIn(_ context: ModelContext, at date: Date = Date()) -> TimeEntry? {
        guard openEntries(context).isEmpty else { return nil }
        let entry = TimeEntry(start: date)
        context.insert(entry)
        try? context.save()
        Task { await Reminders.scheduleSmartExit(clockedInAt: date) }
        return entry
    }

    /// Cierra el turno abierto (y las incidencias abiertas) a la hora indicada.
    static func clockOut(_ context: ModelContext, at date: Date = Date()) {
        for entry in openEntries(context) {
            entry.end = max(date, entry.start)
        }
        for incident in openIncidents(context) {
            incident.end = max(date, incident.start)
        }
        try? context.save()
        Reminders.cancelSmartExit()
    }

    /// Alterna entrada/salida. Devuelve `true` si después hay un turno abierto.
    @discardableResult
    static func toggle(_ context: ModelContext, at date: Date = Date()) -> Bool {
        if openEntries(context).isEmpty {
            clockIn(context, at: date)
            return true
        }
        clockOut(context, at: date)
        return false
    }

    static func deleteEntry(id: UUID, in context: ModelContext) {
        let descriptor = FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.id == id })
        if let entry = try? context.fetch(descriptor).first {
            context.delete(entry)
            try? context.save()
            Reminders.cancelSmartExit()
        }
    }
}

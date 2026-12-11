import Foundation
import SwiftData
import UserNotifications

/// Contenedor de datos compartido: lo usan la app, los atajos, las notificaciones y la ubicación
/// (que pueden despertar la app en segundo plano sin pasar por ninguna pantalla).
enum AppContainer {
    static let schema = Schema([TimeEntry.self, DayMark.self, Payslip.self, Incident.self, BaseEvent.self, Stop.self, Trip.self])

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
    @discardableResult
    static func logBaseEvent(_ context: ModelContext, leaving: Bool, at date: Date = Date(), place: String = "", isZone: Bool = false) -> BaseEvent {
        let event = BaseEvent(time: date, leaving: leaving, place: place, isZone: isZone)
        context.insert(event)
        try? context.save()
        return event
    }

    /// Último movimiento de base (las zonas de trabajo no cuentan).
    static func lastBaseEvent(_ context: ModelContext) -> BaseEvent? {
        var descriptor = FetchDescriptor<BaseEvent>(
            predicate: #Predicate { !$0.isZone },
            sortBy: [SortDescriptor(\.time, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// `true` si el último movimiento de base fue una llegada.
    static func isInBase(_ context: ModelContext) -> Bool {
        guard let last = lastBaseEvent(context) else { return false }
        return !last.leaving
    }

    /// ¿Hay ya alguna salida de base anotada desde `date`?
    static func hasDeparture(since date: Date, in context: ModelContext) -> Bool {
        let descriptor = FetchDescriptor<BaseEvent>(predicate: #Predicate { $0.leaving && !$0.isZone && $0.time >= date })
        return ((try? context.fetchCount(descriptor)) ?? 0) > 0
    }

    /// Hora prevista de fin para un turno que empezó en `start` (siguiente hora de fin de turno).
    static func plannedEnd(after start: Date) -> Date? {
        let defaults = UserDefaults.standard
        guard let minutes = defaults.object(forKey: Prefs.shiftEnd) as? Int, minutes >= 0 else { return nil }
        let calendar = Calendar.current
        guard let sameDay = calendar.date(byAdding: .minute, value: minutes, to: calendar.startOfDay(for: start)) else { return nil }
        return sameDay > start ? sameDay : calendar.date(byAdding: .day, value: 1, to: sameDay)
    }

    /// Descansos manuales todavía en curso.
    static func openStops(_ context: ModelContext) -> [Stop] {
        let descriptor = FetchDescriptor<Stop>(predicate: #Predicate { $0.end == nil && $0.kind == "rest" })
        return (try? context.fetch(descriptor)) ?? []
    }

    /// Empieza o termina un descanso manual. Solo con un turno abierto.
    static func toggleRest(_ context: ModelContext, at date: Date = Date()) {
        if let open = openStops(context).first {
            open.end = max(date, open.start)
        } else if !openEntries(context).isEmpty {
            context.insert(Stop(start: date, end: nil, kind: "rest"))
        }
        try? context.save()
        ShiftSync.refresh(context)
    }

    /// Servicios activos (con pasajero, en trayecto...) todavía en curso.
    static func openServices(_ context: ModelContext) -> [Stop] {
        let descriptor = FetchDescriptor<Stop>(predicate: #Predicate { $0.end == nil && $0.kind == "service" })
        return (try? context.fetch(descriptor)) ?? []
    }

    /// Empieza o termina un servicio activo. Solo con un turno abierto. Cuenta como trabajo y, estando fuera de
    /// la zona de trabajo, evita que ese rato se anote como "fuera de zona".
    static func toggleService(_ context: ModelContext, at date: Date = Date()) {
        if let open = openServices(context).first {
            open.end = max(date, open.start)
        } else if !openEntries(context).isEmpty {
            for item in openReturns(context) { item.end = max(date, item.start) }
            context.insert(Stop(start: date, end: nil, kind: "service"))
        }
        try? context.save()
        ShiftSync.refresh(context)
    }

    // MARK: - Viajes

    static func openTrips(_ context: ModelContext) -> [Trip] {
        let descriptor = FetchDescriptor<Trip>(predicate: #Predicate { $0.end == nil })
        return (try? context.fetch(descriptor)) ?? []
    }

    /// "Viaje en curso": empieza a grabar el recorrido. Cuenta como servicio activo (no como fuera de zona).
    /// Solo con un turno abierto y sin otro viaje en curso.
    @discardableResult
    static func startTrip(_ context: ModelContext, at date: Date = Date()) -> Trip? {
        guard !openEntries(context).isEmpty, openTrips(context).isEmpty else { return nil }
        for item in openReturns(context) { item.end = max(date, item.start) }
        if openServices(context).isEmpty {
            context.insert(Stop(start: date, end: nil, kind: "service"))
        }
        let trip = Trip(start: date)
        context.insert(trip)
        try? context.save()
        #if os(iOS)
        TripRecorder.shared.begin(tripID: trip.id)
        #endif
        ShiftSync.refresh(context)
        return trip
    }

    /// "Viaje finalizado": guarda el recorrido y termina el servicio.
    static func finishTrip(_ context: ModelContext, at date: Date = Date()) {
        for trip in openTrips(context) { finish(trip, at: date) }
        for service in openServices(context) { service.end = max(date, service.start) }
        try? context.save()
        ShiftSync.refresh(context)
    }

    private static func finish(_ trip: Trip, at date: Date) {
        #if os(iOS)
        if let points = TripRecorder.shared.end(tripID: trip.id) { trip.points = points }
        #endif
        trip.end = max(date, trip.start)
    }

    /// Regresos a la zona de trabajo todavía en curso (se pulsó "Vuelta a zona de trabajo" y aún no has llegado).
    static func openReturns(_ context: ModelContext) -> [Stop] {
        let descriptor = FetchDescriptor<Stop>(predicate: #Predicate { $0.end == nil && $0.kind == "return" })
        return (try? context.fetch(descriptor)) ?? []
    }

    /// "Vuelta a zona de trabajo": termina el servicio en curso y empieza el regreso. Ese regreso cuenta como
    /// trabajo (no como fuera de zona) hasta que entras en la zona.
    static func startReturn(_ context: ModelContext, at date: Date = Date()) {
        guard !openEntries(context).isEmpty, openReturns(context).isEmpty else { return }
        for service in openServices(context) { service.end = max(date, service.start) }
        context.insert(Stop(start: date, end: nil, kind: "return"))
        try? context.save()
        ShiftSync.refresh(context)
    }

    /// Cierra los regresos en curso (al entrar en la zona o al acabar el turno).
    static func closeReturns(_ context: ModelContext, at date: Date) {
        let open = openReturns(context)
        guard !open.isEmpty else { return }
        for item in open { item.end = max(date, item.start) }
        try? context.save()
    }

    /// Último movimiento de zona de trabajo.
    static func lastZoneEvent(_ context: ModelContext) -> BaseEvent? {
        var descriptor = FetchDescriptor<BaseEvent>(
            predicate: #Predicate { $0.isZone },
            sortBy: [SortDescriptor(\.time, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Abre una incidencia rápida (sin texto) o cierra la abierta.
    static func toggleIncident(_ context: ModelContext, at date: Date = Date()) {
        if let open = openIncidents(context).first {
            open.end = max(date, open.start)
        } else if !openEntries(context).isEmpty {
            context.insert(Incident(start: date, text: L("Incidencia sin detalle")))
        }
        try? context.save()
        ShiftSync.refresh(context)
    }

    /// Hasta cuándo no se puede iniciar jornada: acabado un turno, no se abre otro hasta la siguiente hora de
    /// inicio configurada. `early` adelanta ese momento (se usa en los fichajes automáticos por ubicación,
    /// para que llegar un poco antes no se pierda). `nil` si se puede iniciar ya.
    static func startLockedUntil(_ context: ModelContext, now: Date = Date(), early: TimeInterval = 0) -> Date? {
        guard let minutes = UserDefaults.standard.object(forKey: Prefs.shiftStart) as? Int, minutes >= 0 else { return nil }
        let from = now.addingTimeInterval(-3 * 86_400)
        let recent = (try? context.fetch(FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.start >= from }))) ?? []
        guard let lastEnd = recent.compactMap(\.end).max(),
              let next = StartLock.nextStart(after: lastEnd, minutes: minutes) else { return nil }
        let until = next.addingTimeInterval(-early)
        return until > now ? until : nil
    }

    /// Ficha la entrada si no hay ya un turno abierto y no está cerrada la jornada de hoy.
    /// Devuelve el tramo creado.
    @discardableResult
    static func clockIn(_ context: ModelContext, at date: Date = Date(), automatic: Bool = false) -> TimeEntry? {
        guard openEntries(context).isEmpty else { return nil }
        guard startLockedUntil(context, now: date, early: automatic ? 3600 : 0) == nil else { return nil }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["ask-start"])
        let entry = TimeEntry(start: date)
        context.insert(entry)
        try? context.save()
        Task { await Reminders.scheduleSmartExit(clockedInAt: date) }
        ShiftSync.refresh(context)
        return entry
    }

    /// Cierra el turno abierto (y las incidencias abiertas) a la hora indicada.
    static func clockOut(_ context: ModelContext, at date: Date = Date()) {
        let firstStart = openEntries(context).map(\.start).min()
        defer {
            if let firstStart { ShiftSummary.notify(context, firstStart: firstStart, end: date) }
        }
        for entry in openEntries(context) {
            entry.end = max(date, entry.start)
        }
        for incident in openIncidents(context) {
            incident.end = max(date, incident.start)
        }
        for stop in openStops(context) + openServices(context) + openReturns(context) {
            stop.end = max(date, stop.start)
        }
        for trip in openTrips(context) {
            finish(trip, at: date)
        }
        try? context.save()
        Reminders.cancelSmartExit()
        ShiftSync.refresh(context)
    }

    /// Alterna entrada/salida. Devuelve `true` si después hay un turno abierto.
    @discardableResult
    static func toggle(_ context: ModelContext, at date: Date = Date()) -> Bool {
        if openEntries(context).isEmpty {
            return clockIn(context, at: date) != nil
        }
        clockOut(context, at: date)
        return false
    }

    /// Borra el fichaje que empezó a esa hora (con un margen de un minuto). Devuelve `true` si había uno.
    @discardableResult
    static func deleteEntry(startingNear time: Date, in context: ModelContext) -> Bool {
        let from = time.addingTimeInterval(-60)
        let to = time.addingTimeInterval(60)
        let descriptor = FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.start >= from && $0.start <= to })
        guard let entry = try? context.fetch(descriptor).first else { return false }
        context.delete(entry)
        try? context.save()
        Reminders.cancelSmartExit()
        ShiftSync.refresh(context)
        return true
    }

    static func deleteEntry(id: UUID, in context: ModelContext) {
        let descriptor = FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.id == id })
        if let entry = try? context.fetch(descriptor).first {
            context.delete(entry)
            try? context.save()
            Reminders.cancelSmartExit()
            ShiftSync.refresh(context)
        }
    }
}


/// Aplica a la base de datos las órdenes dadas desde widgets, la isla dinámica o el reloj.
@MainActor
enum CommandRunner {
    static func drain(_ context: ModelContext) {
        let commands = CommandQueue.pending()
        guard !commands.isEmpty else { return }
        for command in commands {
            let open = !ClockService.openEntries(context).isEmpty
            switch command.kind {
            case .toggle:
                if open { ClockService.clockOut(context, at: command.time) } else { ClockService.clockIn(context, at: command.time) }
            case .finish:
                if open { ClockService.clockOut(context, at: command.time) }
            case .incident:
                if ClockService.openIncidents(context).isEmpty { ClockService.toggleIncident(context, at: command.time) }
            case .incidentEnd:
                if !ClockService.openIncidents(context).isEmpty { ClockService.toggleIncident(context, at: command.time) }
            case .rest:
                ClockService.toggleRest(context, at: command.time)
            case .baseEnter:
                if PlaceEvents.isVehicleMode { PlaceEvents.enter(place: PlaceEvents.defaultBaseName(), at: command.time) }
            case .baseLeave:
                if PlaceEvents.isVehicleMode { PlaceEvents.exit(place: PlaceEvents.defaultBaseName(), at: command.time) }
            }
        }
        CommandQueue.remove(Set(commands.map(\.id)))
        PlaceEvents.reconcileStart(context)
        ShiftSync.refresh(context)
    }
}

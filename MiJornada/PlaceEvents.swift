import Foundation
import CoreLocation
import SwiftData
import UserNotifications

/// La lógica de qué hacer al entrar o salir de una base o zona, y al detectar una parada larga.
/// No depende de la ubicación real: la usan el vigilante de ubicación (iPhone) y el panel de
/// simulación (también en Mac), así que se puede probar sin salir a la calle.
@MainActor
enum PlaceEvents {
    static var isVehicleMode: Bool {
        UserDefaults.standard.string(forKey: Prefs.workPlace) == "vehicle"
    }

    /// ¿Empezar a contar sola a la hora de inicio si ya estás en base? (por defecto, sí)
    static var autoStartEnabled: Bool {
        UserDefaults.standard.object(forKey: Prefs.autoStartAtBase) as? Bool ?? true
    }

    static var baseNoticesEnabled: Bool {
        UserDefaults.standard.object(forKey: Prefs.baseNotices) as? Bool ?? true
    }

    /// Avisa de que se ha detectado una llegada o salida de base, con la hora anotada.
    private static func noticeBase(entering: Bool, place: String, at time: Date) {
        guard baseNoticesEnabled else { return }
        let hour = time.formatted(date: .omitted, time: .shortened)
        let name = place.isEmpty ? L("la base") : place
        NotificationCoordinator.post(
            id: "base-event",
            title: entering ? L("Llegada a base") : L("Salida de base"),
            body: entering ? LF("Has llegado a %@ a las %@.", name, hour) : LF("Has salido de %@ a las %@.", name, hour),
            category: "BASE_EVENT",
            userInfo: ["time": time.timeIntervalSince1970]
        )
    }

    /// Nombre de la base cuando solo hay una guardada; vacío si hay varias o ninguna
    /// (con los botones manuales no sabemos en cuál estás).
    static func defaultBaseName() -> String {
        let bases = WorkPlaces.load().filter { !$0.isZone }
        return bases.count == 1 ? bases[0].name : ""
    }

    /// Hora de inicio del turno más cercana a `date` (anterior o posterior), si está a menos de 3 h.
    private static func nearestPlannedStart(to date: Date) -> Date? {
        guard let minutes = UserDefaults.standard.object(forKey: Prefs.shiftStart) as? Int, minutes >= 0 else { return nil }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        let candidates = [-1, 0, 1].compactMap { offset -> Date? in
            guard let base = calendar.date(byAdding: .day, value: offset, to: day) else { return nil }
            return calendar.date(byAdding: .minute, value: minutes, to: base)
        }
        guard let nearest = candidates.min(by: { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) }),
              abs(nearest.timeIntervalSince(date)) <= 3 * 3600 else { return nil }
        return nearest
    }

    /// Si rechazaste el inicio automático de esa hora (con "Deshacer"), no se vuelve a proponer.
    private static func wasDismissed(_ start: Date) -> Bool {
        let stored = UserDefaults.standard.double(forKey: Prefs.autoStartDismissed)
        return stored > 0 && abs(stored - start.timeIntervalSince1970) < 60
    }

    static func dismissAutoStart(at time: Date) {
        UserDefaults.standard.set(time.timeIntervalSince1970, forKey: Prefs.autoStartDismissed)
    }

    /// Modo conductor: si estás en base a la hora de inicio de tu turno (o llegas después), el turno empieza
    /// a contar solo, con esa hora exacta. Se llama cada vez que la app se despierta (al abrirla, al recibir una
    /// orden de un widget, al llegar a base...), así que el registro puede crearse un poco más tarde que la hora
    /// que lleva, pero siempre con la hora correcta.
    @discardableResult
    static func reconcileStart(_ context: ModelContext, now: Date = Date()) -> TimeEntry? {
        guard isVehicleMode, autoStartEnabled, ClockService.openEntries(context).isEmpty else { return nil }
        guard let last = ClockService.lastBaseEvent(context), !last.leaving else { return nil }
        let arrival = last.time
        guard arrival <= now, let planned = nearestPlannedStart(to: arrival) else { return nil }
        let start = max(arrival, planned)
        guard now >= start, !wasDismissed(start) else { return nil }

        // Si ya acabaste un turno estando en base (o hay uno posterior a la llegada), no se abre otro.
        let cutoff = arrival.addingTimeInterval(-2 * 86_400)
        let recent = (try? context.fetch(FetchDescriptor<TimeEntry>(predicate: #Predicate { $0.start >= cutoff }))) ?? []
        guard !recent.contains(where: { ($0.end ?? .distantFuture) > arrival }) else { return nil }

        guard let entry = ClockService.clockIn(context, at: start, automatic: true) else { return nil }
        UserDefaults.standard.removeObject(forKey: Prefs.baseArrivedAt)
        if start == arrival {
            // Llegaste con el turno ya empezado: se avisa al momento. Si no, el aviso de la hora de inicio ya salió.
            notifyClockedIn(entry, body: LF("Estás en base: jornada iniciada a las %@.", start.formatted(date: .omitted, time: .shortened)))
        }
        return entry
    }

    /// Hora de inicio del turno más cercana a la llegada (si está a menos de 3 h), para no
    /// contar como jornada el rato que esperas en base antes de empezar.
    private static func registeredStart(arrival: Date, now: Date) -> Date {
        let defaults = UserDefaults.standard
        guard let minutes = defaults.object(forKey: Prefs.shiftStart) as? Int, minutes >= 0 else { return min(arrival, now) }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: arrival)
        let candidates = [-1, 0, 1].compactMap { offset -> Date? in
            guard let base = calendar.date(byAdding: .day, value: offset, to: day) else { return nil }
            return calendar.date(byAdding: .minute, value: minutes, to: base)
        }
        let nearest = candidates.min { abs($0.timeIntervalSince(arrival)) < abs($1.timeIntervalSince(arrival)) }
        if let nearest, abs(nearest.timeIntervalSince(arrival)) <= 3 * 3600, nearest > arrival {
            return min(nearest, now)
        }
        return min(arrival, now)
    }

    private static func notifyClockedIn(_ entry: TimeEntry, body: String) {
        NotificationCoordinator.post(
            id: "auto-in",
            title: L("Entrada fichada"),
            body: body,
            category: NotificationKind.autoIn,
            userInfo: ["entryID": entry.id.uuidString, "time": entry.start.timeIntervalSince1970]
        )
    }

    private static func askIfFinished(body: String, category: String = NotificationKind.askOut) {
        NotificationCoordinator.post(
            id: "ask-out",
            title: L("¿Has acabado?"),
            body: body,
            category: category,
            userInfo: ["time": Date().timeIntervalSince1970]
        )
    }

    /// Hora prevista de salida de la base (el inicio del tramo pagado, o el inicio del turno).
    private static func plannedDeparture(near now: Date) -> Date? {
        let defaults = UserDefaults.standard
        let paid = defaults.object(forKey: Prefs.paidFrom) as? Int ?? -1
        let shift = defaults.object(forKey: Prefs.shiftStart) as? Int ?? -1
        let minutes = paid >= 0 ? paid : shift
        guard minutes >= 0 else { return nil }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: now)
        return [-1, 0].compactMap { offset -> Date? in
            guard let base = calendar.date(byAdding: .day, value: offset, to: day) else { return nil }
            return calendar.date(byAdding: .minute, value: minutes, to: base)
        }
        .filter { $0 <= now && now.timeIntervalSince($0) <= 3 * 3600 }
        .max()
    }

    /// Si es la primera salida del turno y sales más tarde de lo previsto, pregunta el motivo.
    private static func askLateReason(event: BaseEvent) {
        guard let planned = plannedDeparture(near: event.time), event.time.timeIntervalSince(planned) > 120 else { return }
        event.askReason = true
        try? event.modelContext?.save()
        NotificationCoordinator.post(
            id: "late-out",
            title: L("Salida más tarde de lo previsto"),
            body: LF("Has salido de base a las %@, más tarde de las %@. ¿Quieres indicar el motivo?",
                     event.time.formatted(date: .omitted, time: .shortened),
                     planned.formatted(date: .omitted, time: .shortened)),
            category: NotificationKind.lateOut,
            userInfo: ["eventID": event.id.uuidString]
        )
    }

    /// Al llegar a base antes de empezar, avisa a la hora de inicio del turno para fichar.
    private static func scheduleStartPrompt(arrival: Date) {
        guard let minutes = UserDefaults.standard.object(forKey: Prefs.shiftStart) as? Int, minutes >= 0 else { return }
        let calendar = Calendar.current
        let candidates = [0, 1].compactMap { offset -> Date? in
            guard let base = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: arrival)) else { return nil }
            return calendar.date(byAdding: .minute, value: minutes, to: base)
        }
        guard let start = candidates.filter({ $0 > arrival && $0.timeIntervalSince(arrival) <= 3 * 3600 }).min() else { return }
        let content = UNMutableNotificationContent()
        content.title = L("Inicio de jornada")
        if autoStartEnabled {
            content.body = LF("Son las %@: tu jornada ya cuenta desde esta hora. ¿Es correcto?", start.formatted(date: .omitted, time: .shortened))
            content.categoryIdentifier = NotificationKind.autoIn
        } else {
            content.body = LF("Son las %@. ¿Fichas la entrada?", start.formatted(date: .omitted, time: .shortened))
            content.categoryIdentifier = NotificationKind.askIn
        }
        content.sound = .default
        content.userInfo = ["time": start.timeIntervalSince1970]
        let interval = max(1, start.timeIntervalSinceNow)
        let request = UNNotificationRequest(
            identifier: "ask-start",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        )
        UNUserNotificationCenter.current().add(request)
    }

    /// Parada mínima que se considera "larga" y de la que se pregunta el motivo.
    private static let minStop: TimeInterval = 9 * 60

    /// Red de seguridad para la base: si el sistema detecta que has estado parado junto a ella (también bajo tierra,
    /// donde no hay GPS), anota la llegada y la salida con sus horas reales aunque el aviso de la región no llegara.
    private static func inferBase(arrival: Date, departure: Date, coordinate: CLLocationCoordinate2D) {
        guard isVehicleMode else { return }
        let here = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let bases = WorkPlaces.load().filter { !$0.isZone }
        guard let base = bases.first(where: { place in
            ZoneGeometry.contains(place, lat: coordinate.latitude, lon: coordinate.longitude)
                || here.distance(from: CLLocation(latitude: place.lat, longitude: place.lon)) <= place.radius + 150
        }) else { return }
        let context = AppContainer.shared.mainContext
        let now = Date()
        if arrival != .distantPast, arrival <= now {
            let last = ClockService.lastBaseEvent(context)
            if last == nil || (last?.leaving == true && (last?.time ?? .distantPast) < arrival) {
                enter(place: base.name, at: arrival, auto: true)
                UserDefaults.standard.set(1, forKey: "baseIn-\(base.id.uuidString)")
            }
        }
        if departure != .distantFuture, departure <= now {
            let last = ClockService.lastBaseEvent(context)
            if let last, !last.leaving, last.time < departure {
                exit(place: base.name, at: departure, auto: true)
                UserDefaults.standard.set(0, forKey: "baseIn-\(base.id.uuidString)")
            }
        }
    }

    @discardableResult
    static func visit(arrival: Date, departure: Date, coordinate: CLLocationCoordinate2D) -> Bool {
        inferBase(arrival: arrival, departure: departure, coordinate: coordinate)
        guard arrival != .distantPast, departure != .distantFuture, departure.timeIntervalSince(arrival) >= minStop else { return false }

        // Las paradas en la propia base ya quedan reflejadas por las salidas y vueltas.
        let here = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let nearBase = WorkPlaces.load().filter { !$0.isZone }.contains { place in
            here.distance(from: CLLocation(latitude: place.lat, longitude: place.lon)) <= place.radius + 100
        }
        guard !nearBase else { return false }

        let context = AppContainer.shared.mainContext
        // Solo cuenta si ocurrió durante un turno.
        let entries = (try? context.fetch(FetchDescriptor<TimeEntry>())) ?? []
        guard entries.contains(where: { $0.start <= arrival && ($0.end ?? Date()) >= arrival }) else { return false }
        let existing = (try? context.fetch(FetchDescriptor<Stop>())) ?? []
        guard !existing.contains(where: { abs($0.start.timeIntervalSince(arrival)) < 60 }) else { return false }

        let stop = Stop(start: arrival, end: departure)
        context.insert(stop)
        try? context.save()

        let minutes = Int(departure.timeIntervalSince(arrival) / 60)
        NotificationCoordinator.post(
            id: "stop-\(stop.id.uuidString)",
            title: LF("Parada de %lld min", minutes),
            body: LF("De %@ a %@. ¿Qué ha sido?",
                     arrival.formatted(date: .omitted, time: .standard),
                     departure.formatted(date: .omitted, time: .standard)),
            category: NotificationKind.stop,
            userInfo: ["stopID": stop.id.uuidString]
        )
        return true
    }

    static func region(id: String, entering: Bool) {
        guard let place = WorkPlaces.load().first(where: { $0.id.uuidString == id }) else { return }
        if place.isZone {
            #if os(iOS)
            // El sistema avisa al cruzar el círculo que envuelve la zona; la posición exacta decide si estás dentro.
            GeofenceManager.shared.evaluateNow()
            #else
            zone(place, entering: entering)
            #endif
        } else if place.hasPolygon {
            #if os(iOS)
            // Base dibujada: el círculo que la envuelve solo avisa de que estás cerca. Entre el círculo y el contorno
            // (por ejemplo, pasando por la ronda) no se anota nada; la posición exacta decide si entras o sales.
            UserDefaults.standard.set(entering ? Date().timeIntervalSince1970 : 0, forKey: Prefs.polygonWatch)
            GeofenceManager.shared.evaluateNow()
            GeofenceManager.shared.syncTracking()
            #else
            if entering { enter(place: place.name, auto: true) } else { exit(place: place.name, auto: true) }
            #endif
        } else if entering {
            enter(place: place.name, auto: true)
        } else {
            exit(place: place.name, auto: true)
        }
    }

    /// Margen (metros) que hay que alejarse del contorno de una base dibujada para dar la salida por buena.
    private static let baseExitMargin = 20.0

    /// Bases dibujadas: anota la llegada al entrar en el contorno y la salida al alejarse un poco de él.
    static func evaluateBases(at coordinate: CLLocationCoordinate2D, time: Date = Date()) {
        let bases = WorkPlaces.load().filter { !$0.isZone && $0.hasPolygon }
        guard !bases.isEmpty else { return }
        let defaults = UserDefaults.standard
        let when = min(time, Date())
        for base in bases {
            guard let polygon = base.polygon else { continue }
            let key = "baseIn-\(base.id.uuidString)"
            let previous = defaults.object(forKey: key) as? Int
            let inside = ZoneGeometry.contains(polygon, lat: coordinate.latitude, lon: coordinate.longitude)
            if inside {
                guard previous != 1 else { continue }
                defaults.set(1, forKey: key)
                // Primera lectura estando ya dentro: solo se anota si el último movimiento no fue ya una llegada.
                let last = ClockService.lastBaseEvent(AppContainer.shared.mainContext)
                if previous != nil || last == nil || last?.leaving == true {
                    enter(place: base.name, at: when, auto: true)
                }
            } else {
                guard previous == 1 else {
                    if previous == nil { defaults.set(0, forKey: key) }
                    continue
                }
                let away = ZoneGeometry.edgeDistance(polygon, lat: coordinate.latitude, lon: coordinate.longitude)
                guard away >= baseExitMargin else { continue }
                defaults.set(0, forKey: key)
                exit(place: base.name, at: when, auto: true)
            }
        }
    }

    /// Con una ubicación nueva, comprueba si estás dentro de alguna zona de trabajo y anota el cambio.
    /// Cuenta como "dentro" estar en cualquiera de las zonas guardadas.
    static func evaluateZones(at coordinate: CLLocationCoordinate2D, time: Date = Date()) {
        evaluateBases(at: coordinate, time: time)
        let zones = WorkPlaces.load().filter(\.isZone)
        guard !zones.isEmpty else { return }
        let now = Date()
        let when = min(time, now)
        let current = zones.first { ZoneGeometry.contains($0, lat: coordinate.latitude, lon: coordinate.longitude) }
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: Prefs.zoneState) as? Int
        defaults.set(current == nil ? 0 : 1, forKey: Prefs.zoneState)
        if let current { defaults.set(current.name, forKey: Prefs.zoneLastName) }
        // La primera lectura solo fija el estado: no se inventa una salida.
        guard let previous, (previous == 1) != (current != nil) else { return }
        let name = current?.name ?? (defaults.string(forKey: Prefs.zoneLastName) ?? "")
        logZone(entering: current != nil, name: name, at: when)
    }

    /// Zona de trabajo (empresa o propia): solo se anotan las entradas y salidas durante el turno.
    static func zone(_ place: WorkPlace, entering: Bool, at time: Date = Date()) {
        UserDefaults.standard.set(entering ? 1 : 0, forKey: Prefs.zoneState)
        UserDefaults.standard.set(place.name, forKey: Prefs.zoneLastName)
        logZone(entering: entering, name: place.name, at: time)
    }

    /// Anota una salida de zona o una vuelta a ella, sin repetir el último movimiento. Devuelve el evento creado.
    @discardableResult
    static func logZone(entering: Bool, name: String, at time: Date = Date(), notify: Bool = true) -> BaseEvent? {
        let context = AppContainer.shared.mainContext
        guard !ClockService.openEntries(context).isEmpty else { return nil }
        // Al llegar a la zona termina el regreso que se hubiera marcado.
        if entering { ClockService.closeReturns(context, at: time) }
        // Entrar sin haber salido, o salir estando ya fuera, no cambia nada.
        let outside = ClockService.lastZoneEvent(context)?.leaving ?? false
        guard outside == entering else { return nil }
        let event = ClockService.logBaseEvent(context, leaving: !entering, at: time, place: name, isZone: true)
        if !entering && notify {
            NotificationCoordinator.post(
                id: "zone-out",
                title: L("Fuera de la zona de trabajo"),
                body: L("Si estás en un servicio, indícalo para que este rato no cuente como fuera de zona."),
                category: NotificationKind.zoneOut,
                userInfo: ["time": time.timeIntervalSince1970]
            )
        }
        ShiftSync.refresh(context)
        return event
    }

    static func enter(place: String, at time: Date = Date(), auto: Bool = false) {
        let context = AppContainer.shared.mainContext
        if isVehicleMode {
            let now = time
            if auto { noticeBase(entering: true, place: place, at: now) }
            ClockService.logBaseEvent(context, leaving: false, at: now, place: place)
            if ClockService.openEntries(context).isEmpty {
                // Llegas a base: se anota. La jornada empieza a la hora de inicio de tu turno.
                UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Prefs.baseArrivedAt)
                scheduleStartPrompt(arrival: now)
                reconcileStart(context)
            } else if let start = ClockService.openEntries(context).map(\.start).min(),
                      let end = ClockService.plannedEnd(after: start), now >= end {
                // Vuelves a base pasada la hora de fin: pregunta si has terminado.
                askIfFinished(body: L("Has vuelto a la base. ¿Has terminado la jornada?"), category: NotificationKind.askOutBase)
            }
            ShiftSync.refresh(context)
            return
        }
        guard let entry = ClockService.clockIn(context, automatic: true) else { return }
        notifyClockedIn(entry, body: LF("Has llegado al trabajo: entrada a las %@.", entry.start.formatted(date: .omitted, time: .shortened)))
    }

    static func exit(place: String, at time: Date = Date(), auto: Bool = false) {
        let context = AppContainer.shared.mainContext
        if isVehicleMode {
            let now = time
            if auto { noticeBase(entering: false, place: place, at: now) }
            let open = ClockService.openEntries(context)
            let firstDeparture = open.map(\.start).min().map { !ClockService.hasDeparture(since: $0, in: context) } ?? true
            let event = ClockService.logBaseEvent(context, leaving: true, at: now, place: place)
            if open.isEmpty {
                let stored = UserDefaults.standard.double(forKey: Prefs.baseArrivedAt)
                let arrival = stored > 0 ? Date(timeIntervalSince1970: stored) : now
                UserDefaults.standard.removeObject(forKey: Prefs.baseArrivedAt)
                let start = registeredStart(arrival: arrival, now: now)
                // Si dijiste "Deshacer" al inicio automático de esa hora, salir de base no lo reabre.
                if !wasDismissed(start), let entry = ClockService.clockIn(context, at: start, automatic: true) {
                    notifyClockedIn(entry, body: LF("Has salido de base: entrada a las %@.", entry.start.formatted(date: .omitted, time: .shortened)))
                }
                askLateReason(event: event)
            } else if firstDeparture {
                askLateReason(event: event)
            }
            ShiftSync.refresh(context)
            return
        }
        guard !ClockService.openEntries(context).isEmpty else { return }
        askIfFinished(body: L("Has salido de la zona de trabajo. ¿Ficho la salida?"))
    }
}

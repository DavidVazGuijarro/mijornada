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
            userInfo: ["entryID": entry.id.uuidString]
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
        content.body = LF("Son las %@. ¿Fichas la entrada?", start.formatted(date: .omitted, time: .shortened))
        content.sound = .default
        content.categoryIdentifier = NotificationKind.askIn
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

    @discardableResult
    static func visit(arrival: Date, departure: Date, coordinate: CLLocationCoordinate2D) -> Bool {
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
            zone(place, entering: entering)
        } else if entering {
            enter(place: place.name)
        } else {
            exit(place: place.name)
        }
    }

    /// Zona de trabajo marcada por la empresa: solo se anotan las entradas y salidas durante el turno.
    static func zone(_ place: WorkPlace, entering: Bool) {
        let context = AppContainer.shared.mainContext
        guard !ClockService.openEntries(context).isEmpty else { return }
        ClockService.logBaseEvent(context, leaving: !entering, place: place.name, isZone: true)
        if !entering {
            NotificationCoordinator.post(
                id: "zone-out",
                title: L("Fuera de la zona de trabajo"),
                body: LF("Has salido de la zona %@ con el turno abierto.", place.name),
                category: "",
                userInfo: [:]
            )
        }
    }

    static func enter(place: String) {
        let context = AppContainer.shared.mainContext
        if isVehicleMode {
            let now = Date()
            ClockService.logBaseEvent(context, leaving: false, at: now, place: place)
            if ClockService.openEntries(context).isEmpty {
                // Llegas a base: se anota. La jornada empieza a la hora de inicio de tu turno.
                UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Prefs.baseArrivedAt)
                scheduleStartPrompt(arrival: now)
            } else if let start = ClockService.openEntries(context).map(\.start).min(),
                      let end = ClockService.plannedEnd(after: start), now >= end {
                // Vuelves a base pasada la hora de fin: pregunta si has terminado.
                askIfFinished(body: L("Has vuelto a la base. ¿Has terminado la jornada?"), category: NotificationKind.askOutBase)
            }
            return
        }
        guard let entry = ClockService.clockIn(context) else { return }
        notifyClockedIn(entry, body: LF("Has llegado al trabajo: entrada a las %@.", entry.start.formatted(date: .omitted, time: .shortened)))
    }

    static func exit(place: String) {
        let context = AppContainer.shared.mainContext
        if isVehicleMode {
            let now = Date()
            let open = ClockService.openEntries(context)
            let firstDeparture = open.map(\.start).min().map { !ClockService.hasDeparture(since: $0, in: context) } ?? true
            let event = ClockService.logBaseEvent(context, leaving: true, at: now, place: place)
            if open.isEmpty {
                let stored = UserDefaults.standard.double(forKey: Prefs.baseArrivedAt)
                let arrival = stored > 0 ? Date(timeIntervalSince1970: stored) : now
                UserDefaults.standard.removeObject(forKey: Prefs.baseArrivedAt)
                if let entry = ClockService.clockIn(context, at: registeredStart(arrival: arrival, now: now)) {
                    notifyClockedIn(entry, body: LF("Has salido de base: entrada a las %@.", entry.start.formatted(date: .omitted, time: .shortened)))
                }
                askLateReason(event: event)
            } else if firstDeparture {
                askLateReason(event: event)
            }
            return
        }
        guard !ClockService.openEntries(context).isEmpty else { return }
        askIfFinished(body: L("Has salido de la zona de trabajo. ¿Ficho la salida?"))
    }
}

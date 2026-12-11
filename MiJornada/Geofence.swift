#if os(iOS)
import Foundation
import CoreLocation
import SwiftData
import UserNotifications

/// Fichaje automático al llegar al centro de trabajo.
/// Dos modos:
/// - Centro fijo: al entrar ficha la entrada (a cualquier hora, con opción de deshacer); al salir NO ficha,
///   pregunta si has acabado, porque a veces se pasa por el sitio sin plegar.
/// - Base de vehículo (conductores): al salir de base ficha la entrada con la hora de inicio de tu turno
///   (no cuenta la espera en base); anota cada salida y vuelta a base, y solo pregunta si has terminado cuando ya ha pasado la hora de fin de turno.
/// Usa monitorización de regiones del sistema: no consume batería ni sigue tu ruta, y la ubicación
/// se queda en el dispositivo.
@MainActor
final class GeofenceManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = GeofenceManager()

    @Published private(set) var authorization: CLAuthorizationStatus = .notDetermined
    @Published private(set) var lastError: String?

    private let manager = CLLocationManager()
    private let regionID = "work"
    private var locationCompletion: ((CLLocationCoordinate2D?) -> Void)?

    override private init() {
        super.init()
        manager.delegate = self
        authorization = manager.authorizationStatus
    }

    // MARK: - Estado guardado

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Prefs.geofenceOn) }

    var hasSavedLocation: Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: Prefs.geoLat) != nil && defaults.object(forKey: Prefs.geoLon) != nil
    }

    var radius: Double {
        let value = UserDefaults.standard.object(forKey: Prefs.geoRadius) as? Double ?? 150
        return min(max(value, 100), 500)
    }

    var isAlways: Bool { authorization == .authorizedAlways }

    // MARK: - Acciones

    /// Se llama al abrir la app (también cuando el sistema la despierta por un evento de zona).
    func resumeIfNeeded() {
        guard isEnabled, hasSavedLocation else { return }
        startMonitoring()
    }

    func requestAuthorization() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if manager.authorizationStatus == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        }
    }

    /// Guarda la ubicación actual como centro de trabajo.
    func saveCurrentLocation(completion: @escaping (Bool) -> Void) {
        requestAuthorization()
        locationCompletion = { [weak self] coordinate in
            guard let self, let coordinate else {
                completion(false)
                return
            }
            let defaults = UserDefaults.standard
            defaults.set(coordinate.latitude, forKey: Prefs.geoLat)
            defaults.set(coordinate.longitude, forKey: Prefs.geoLon)
            if self.isEnabled { self.startMonitoring() }
            completion(true)
        }
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.requestLocation()
    }

    func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Prefs.geofenceOn)
        if enabled {
            requestAuthorization()
            startMonitoring()
        } else {
            stopMonitoring()
        }
    }

    func startMonitoring() {
        stopMonitoring()
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self), hasSavedLocation else { return }
        let defaults = UserDefaults.standard
        let center = CLLocationCoordinate2D(
            latitude: defaults.double(forKey: Prefs.geoLat),
            longitude: defaults.double(forKey: Prefs.geoLon)
        )
        let region = CLCircularRegion(
            center: center,
            radius: min(radius, manager.maximumRegionMonitoringDistance),
            identifier: regionID
        )
        region.notifyOnEntry = true
        region.notifyOnExit = true
        manager.startMonitoring(for: region)
    }

    func stopMonitoring() {
        for region in manager.monitoredRegions where region.identifier == regionID {
            manager.stopMonitoring(for: region)
        }
    }

    // MARK: - Eventos

    private var isVehicleMode: Bool {
        UserDefaults.standard.string(forKey: Prefs.workPlace) == "vehicle"
    }

    /// Hora de inicio del turno más cercana a la llegada (si está a menos de 3 h), para no
    /// contar como jornada el rato que esperas en base antes de empezar.
    private func registeredStart(arrival: Date, now: Date) -> Date {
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

    private func notifyClockedIn(_ entry: TimeEntry, body: String) {
        NotificationCoordinator.post(
            id: "auto-in",
            title: L("Entrada fichada"),
            body: body,
            category: NotificationKind.autoIn,
            userInfo: ["entryID": entry.id.uuidString]
        )
    }

    private func askIfFinished(body: String, category: String = NotificationKind.askOut) {
        NotificationCoordinator.post(
            id: "ask-out",
            title: L("¿Has acabado?"),
            body: body,
            category: category,
            userInfo: ["time": Date().timeIntervalSince1970]
        )
    }

    /// Hora prevista de salida de la base (el inicio del tramo pagado, o el inicio del turno).
    private func plannedDeparture(near now: Date) -> Date? {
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
    private func askLateReason(event: BaseEvent) {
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
    private func scheduleStartPrompt(arrival: Date) {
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

    private func handleEnter() {
        guard isEnabled else { return }
        let context = AppContainer.shared.mainContext
        if isVehicleMode {
            let now = Date()
            ClockService.logBaseEvent(context, leaving: false, at: now)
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

    private func handleExit() {
        guard isEnabled else { return }
        let context = AppContainer.shared.mainContext
        if isVehicleMode {
            let now = Date()
            let open = ClockService.openEntries(context)
            let firstDeparture = open.map(\.start).min().map { !ClockService.hasDeparture(since: $0, in: context) } ?? true
            let event = ClockService.logBaseEvent(context, leaving: true, at: now)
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

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            if status == .authorizedWhenInUse, self.isEnabled {
                self.manager.requestAlwaysAuthorization()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        Task { @MainActor in self.handleEnter() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        Task { @MainActor in self.handleExit() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coordinate = locations.last?.coordinate
        Task { @MainActor in
            self.locationCompletion?(coordinate)
            self.locationCompletion = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in
            self.lastError = message
            self.locationCompletion?(nil)
            self.locationCompletion = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor in self.lastError = message }
    }
}
#endif

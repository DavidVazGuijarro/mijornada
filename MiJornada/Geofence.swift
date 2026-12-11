#if os(iOS)
import Foundation
import CoreLocation
import SwiftData

/// Fichaje automático al llegar al centro de trabajo.
/// - Al entrar en la zona ficha la entrada (a cualquier hora) y avisa con opción de deshacer.
/// - Al salir NO ficha: pregunta si has acabado, porque a veces se pasa por el sitio sin plegar.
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

    private func handleEnter() {
        guard isEnabled else { return }
        let context = AppContainer.shared.mainContext
        guard let entry = ClockService.clockIn(context) else { return }
        NotificationCoordinator.post(
            id: "auto-in",
            title: L("Entrada fichada"),
            body: LF("Has llegado al trabajo: entrada a las %@.", entry.start.formatted(date: .omitted, time: .shortened)),
            category: NotificationKind.autoIn,
            userInfo: ["entryID": entry.id.uuidString]
        )
    }

    private func handleExit() {
        guard isEnabled else { return }
        let context = AppContainer.shared.mainContext
        guard !ClockService.openEntries(context).isEmpty else { return }
        NotificationCoordinator.post(
            id: "ask-out",
            title: L("¿Has acabado?"),
            body: L("Has salido de la zona de trabajo. ¿Ficho la salida?"),
            category: NotificationKind.askOut,
            userInfo: ["time": Date().timeIntervalSince1970]
        )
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

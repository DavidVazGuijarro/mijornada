#if os(iOS)
import Foundation
import CoreLocation
import SwiftData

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
    private var locationCompletion: ((CLLocationCoordinate2D?) -> Void)?

    override private init() {
        super.init()
        manager.delegate = self
        authorization = manager.authorizationStatus
    }

    // MARK: - Estado guardado

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: Prefs.geofenceOn) }

    var places: [WorkPlace] { WorkPlaces.load() }
    var bases: [WorkPlace] { places.filter { !$0.isZone } }
    var hasSavedLocation: Bool { !bases.isEmpty }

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

    /// Pide la ubicación actual una vez.
    func currentLocation(completion: @escaping (CLLocationCoordinate2D?) -> Void) {
        requestAuthorization()
        locationCompletion = completion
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
        for place in places.prefix(20) {
            let region = CLCircularRegion(
                center: CLLocationCoordinate2D(latitude: place.lat, longitude: place.lon),
                radius: min(place.radius, manager.maximumRegionMonitoringDistance),
                identifier: place.id.uuidString
            )
            region.notifyOnEntry = true
            region.notifyOnExit = true
            manager.startMonitoring(for: region)
        }
        // Paradas largas fuera de la base (solo modo conductor).
        if isVehicleMode { manager.startMonitoringVisits() }
    }

    func stopMonitoring() {
        manager.stopMonitoringVisits()
        for region in manager.monitoredRegions {
            manager.stopMonitoring(for: region)
        }
    }

    private var isVehicleMode: Bool { PlaceEvents.isVehicleMode }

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
        let id = region.identifier
        Task { @MainActor in if self.isEnabled { PlaceEvents.region(id: id, entering: true) } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        let id = region.identifier
        Task { @MainActor in if self.isEnabled { PlaceEvents.region(id: id, entering: false) } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        let arrival = visit.arrivalDate
        let departure = visit.departureDate
        let coordinate = visit.coordinate
        Task { @MainActor in
            guard self.isEnabled, self.isVehicleMode, self.hasSavedLocation else { return }
            PlaceEvents.visit(arrival: arrival, departure: departure, coordinate: coordinate)
        }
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

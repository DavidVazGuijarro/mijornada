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
    var hasZones: Bool { places.contains(where: \.isZone) }
    /// Hay alguna base o zona dibujada en el mapa: el círculo solo avisa y la posición exacta decide.
    var hasPolygonBases: Bool { places.contains { !$0.isZone && $0.hasPolygon } }
    private var needsPositionChecks: Bool { hasZones || hasPolygonBases }
    /// Cuánto dura como máximo la vigilancia de cerca tras entrar en el círculo de una base dibujada.
    private let watchLimit: TimeInterval = 90 * 60
    /// Hay algo que vigilar: una base o una zona de trabajo.
    var hasAnyPlace: Bool { !places.isEmpty }

    /// Seguimiento preciso mientras haya un turno abierto (opcional: gasta más batería).
    var isPreciseTracking: Bool { UserDefaults.standard.bool(forKey: Prefs.preciseZoneTracking) }
    private var isTracking = false

    var isAlways: Bool { authorization == .authorizedAlways }

    // MARK: - Acciones

    /// Se llama al abrir la app (también cuando el sistema la despierta por un evento de zona).
    func resumeIfNeeded() {
        guard isEnabled, hasAnyPlace else { return }
        startMonitoring()
        syncTracking()
        if needsPositionChecks { evaluateNow() }
    }

    /// Pide la ubicación una vez para saber si estás dentro o fuera de las zonas de trabajo.
    func evaluateNow() {
        guard isEnabled, needsPositionChecks else { return }
        manager.desiredAccuracy = hasPolygonBases ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
        manager.requestLocation()
    }

    /// Activa o desactiva el seguimiento continuo según haya un turno abierto y zonas dibujadas.
    /// Solo se guarda la hora de cada entrada o salida de zona, nunca el recorrido.
    func syncTracking() {
        let context = AppContainer.shared.mainContext
        let precise = isPreciseTracking && hasZones && !ClockService.openEntries(context).isEmpty
        // Cerca de una base dibujada (entre su círculo y su contorno) se vigila la posición de cerca, un rato como máximo.
        let since = UserDefaults.standard.double(forKey: Prefs.polygonWatch)
        let near = hasPolygonBases && since > 0 && Date().timeIntervalSince1970 - since < watchLimit
        if since > 0, !near { UserDefaults.standard.set(0, forKey: Prefs.polygonWatch) }
        let shouldTrack = isEnabled && authorization == .authorizedAlways && (precise || near)
        if shouldTrack {
            manager.desiredAccuracy = near ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters
            manager.distanceFilter = near ? 15 : 100
        }
        guard shouldTrack != isTracking else { return }
        isTracking = shouldTrack
        if shouldTrack {
            manager.activityType = .automotiveNavigation
            manager.pausesLocationUpdatesAutomatically = false
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            manager.startUpdatingLocation()
        } else {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
            manager.showsBackgroundLocationIndicator = false
        }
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
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self), hasAnyPlace else { return }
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
        // Zonas dibujadas: el sistema solo vigila círculos, así que además se comprueba tu posición
        // cada vez que cambia de forma notable (unos 500 m), incluso con la app cerrada.
        if needsPositionChecks, CLLocationManager.significantLocationChangeMonitoringAvailable() {
            manager.startMonitoringSignificantLocationChanges()
        }
    }

    func stopMonitoring() {
        manager.stopMonitoringSignificantLocationChanges()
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
            self.syncTracking()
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
        let location = locations.last
        let coordinate = location?.coordinate
        let timestamp = location?.timestamp
        Task { @MainActor in
            self.locationCompletion?(coordinate)
            self.locationCompletion = nil
            if self.isEnabled, let coordinate, let timestamp {
                PlaceEvents.evaluateZones(at: coordinate, time: timestamp)
            }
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

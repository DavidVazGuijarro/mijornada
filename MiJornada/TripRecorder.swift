#if os(iOS)
import Foundation
import CoreLocation
import SwiftData

/// Graba el recorrido de un viaje: ubicación, velocidad y precisión, solo mientras hay un viaje en curso.
/// Los puntos se guardan en el dispositivo cada pocos segundos para no perderlos si el sistema cierra la app.
@MainActor
final class TripRecorder: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = TripRecorder()

    /// Datos en vivo para la pantalla.
    @Published private(set) var liveDistance: Double = 0
    @Published private(set) var liveSpeed: Double = 0
    @Published private(set) var pointCount = 0
    @Published private(set) var deniedMessage: String?

    private let manager = CLLocationManager()
    private var tripID: UUID?
    private var points: [TripPoint] = []
    private var lastSaved = 0
    private static let activeKey = "activeTripID"

    override private init() {
        super.init()
        manager.delegate = self
    }

    var isRecording: Bool { tripID != nil }

    func begin(tripID: UUID) {
        self.tripID = tripID
        points = []
        lastSaved = 0
        liveDistance = 0
        liveSpeed = 0
        pointCount = 0
        deniedMessage = nil
        UserDefaults.standard.set(tripID.uuidString, forKey: Self.activeKey)
        startUpdates()
    }

    /// Para de grabar y devuelve los puntos, o `nil` si no se estaba grabando ese viaje.
    func end(tripID: UUID) -> [TripPoint]? {
        guard self.tripID == tripID else { return nil }
        let result = points
        stopUpdates()
        self.tripID = nil
        points = []
        UserDefaults.standard.removeObject(forKey: Self.activeKey)
        return result
    }

    /// Al abrir la app: si había un viaje en curso, se sigue grabando donde se quedó.
    func resumeIfNeeded(_ context: ModelContext) {
        guard tripID == nil, let open = ClockService.openTrips(context).first else { return }
        tripID = open.id
        points = open.points
        lastSaved = points.count
        pointCount = points.count
        UserDefaults.standard.set(open.id.uuidString, forKey: Self.activeKey)
        startUpdates()
    }

    private func startUpdates() {
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            deniedMessage = L("Sin permiso de ubicación: el viaje se registra pero sin recorrido.")
            return
        default: break
        }
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 10
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        if Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") != nil {
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
        }
        manager.startUpdatingLocation()
    }

    private func stopUpdates() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        manager.showsBackgroundLocationIndicator = false
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if self.tripID != nil { self.startUpdates() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let items = locations.compactMap { location -> TripPoint? in
            guard location.horizontalAccuracy >= 0 else { return nil }
            return TripPoint(
                t: location.timestamp.timeIntervalSinceReferenceDate,
                lat: location.coordinate.latitude,
                lon: location.coordinate.longitude,
                speed: location.speed,
                acc: location.horizontalAccuracy
            ).rounded()
        }
        Task { @MainActor in self.add(items) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func add(_ items: [TripPoint]) {
        guard let tripID else { return }
        for item in items where item.acc <= TripStats.maxAccuracy {
            if let last = points.last, item.t <= last.t { continue }
            if let last = points.last {
                let step = ZoneGeometry.distance(lat1: last.lat, lon1: last.lon, lat2: item.lat, lon2: item.lon)
                if step / max(item.t - last.t, 0.1) <= TripStats.maxPlausibleSpeed { liveDistance += step }
            }
            points.append(item)
            liveSpeed = max(0, item.speed)
        }
        pointCount = points.count
        // Se guarda cada 20 puntos para no perder el recorrido si la app se cierra.
        if points.count - lastSaved >= 20 {
            lastSaved = points.count
            let context = AppContainer.shared.mainContext
            let descriptor = FetchDescriptor<Trip>(predicate: #Predicate { $0.id == tripID })
            if let trip = try? context.fetch(descriptor).first {
                trip.points = points
                try? context.save()
            }
        }
    }
}
#endif

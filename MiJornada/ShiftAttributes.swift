import Foundation
#if canImport(ActivityKit) && os(iOS)
import ActivityKit

/// Datos de la actividad en vivo (pantalla de bloqueo y Dynamic Island).
/// Este archivo se comparte entre la app y la extensión del widget.
struct ShiftAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Desde cuándo corre el tiempo trabajado (nil mientras se descansa).
        var workedAnchor: Date?
        /// Tiempo trabajado congelado durante un descanso.
        var workedFrozen: Double
        var onRest: Bool
        /// Desde cuándo corre el descanso total (solo mientras se descansa).
        var restAnchor: Date?
        var onIncident: Bool
        /// Modo conductor: se muestra el botón de base.
        var vehicleMode: Bool = false
        var inBase: Bool = false
    }

    var startedAt: Date
}

/// Mantiene la actividad en vivo al día. La app puede iniciarla; la extensión solo actualizarla.
enum LiveShift {
    static func state(_ snapshot: ShiftSnapshot) -> ShiftAttributes.ContentState {
        ShiftAttributes.ContentState(
            workedAnchor: snapshot.workedAnchor,
            workedFrozen: snapshot.workedFrozen ?? 0,
            onRest: snapshot.onRest,
            restAnchor: snapshot.restAnchor,
            onIncident: snapshot.onIncident,
            vehicleMode: snapshot.vehicleMode,
            inBase: snapshot.inBase
        )
    }

    static func sync(_ snapshot: ShiftSnapshot, allowStart: Bool) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let activities = Activity<ShiftAttributes>.activities
        guard snapshot.isWorking, let start = snapshot.start else {
            for activity in activities {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
            return
        }
        let content = ActivityContent(state: state(snapshot), staleDate: nil)
        if let current = activities.first {
            Task { await current.update(content) }
        } else if allowStart {
            // Solo se puede iniciar con la app en primer plano; si se ficha en segundo plano,
            // arranca la próxima vez que abras la app.
            _ = try? Activity.request(attributes: ShiftAttributes(startedAt: start), content: content, pushType: nil)
        }
    }
}
#endif

import Foundation
#if canImport(ActivityKit) && os(iOS)
import ActivityKit

/// Datos de la actividad en vivo (pantalla de bloqueo y Dynamic Island).
/// Este archivo se comparte entre la app y la extensión del widget.
struct ShiftAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Instante desde el que corre el cronómetro de tiempo trabajado.
        var workedAnchor: Date
        var onIncident: Bool
    }

    var startedAt: Date
}
#endif

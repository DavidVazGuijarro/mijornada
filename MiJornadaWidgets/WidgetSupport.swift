import SwiftUI
import WidgetKit
import AppIntents

/// Formatos y piezas comunes de los widgets.
enum WFormat {
    /// "32 h 10 min"
    static func hm(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        let absolute = abs(minutes)
        return "\(minutes < 0 ? "-" : "")\(absolute / 60) h \(absolute % 60 < 10 ? "0" : "")\(absolute % 60) min"
    }

    static func signed(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes == 0 { return "0 h 00 min" }
        return (minutes > 0 ? "+" : "") + hm(seconds)
    }

    /// "8:05:09"
    static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let m = (total % 3600) / 60
        let s = total % 60
        return "\(total / 3600):\(m < 10 ? "0" : "")\(m):\(s < 10 ? "0" : "")\(s)"
    }

    static func time(minutes: Int) -> String {
        guard minutes >= 0 else { return "--:--" }
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }
}

/// Un cronómetro que corre (si hay desde cuándo) o un valor fijo.
struct LiveTime: View {
    let anchor: Date?
    let fixed: Double

    var body: some View {
        if let anchor {
            Text(anchor, style: .timer)
        } else {
            Text(WFormat.clock(fixed))
        }
    }
}

/// Botón de widget: pulsa y ejecuta la acción sin abrir la app.
struct WidgetButton<I: AppIntent>: View {
    let intent: I
    let title: LocalizedStringKey
    let symbol: String
    var tint: Color = .accentColor

    var body: some View {
        Button(intent: intent) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(Capsule().fill(tint.opacity(0.18)))
                .foregroundStyle(tint)
        }
        .buttonStyle(.plain)
    }
}

struct ShiftEntry: TimelineEntry {
    let date: Date
    let snapshot: ShiftSnapshot
}

struct ShiftProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShiftEntry {
        var snapshot = ShiftSnapshot()
        snapshot.isWorking = true
        snapshot.start = .now.addingTimeInterval(-3 * 3600)
        snapshot.weekWorked = 22 * 3600
        snapshot.weekExpected = 40 * 3600
        snapshot.monthWorked = 90 * 3600
        snapshot.monthExpected = 160 * 3600
        return ShiftEntry(date: .now, snapshot: snapshot)
    }

    func getSnapshot(in context: Context, completion: @escaping (ShiftEntry) -> Void) {
        completion(ShiftEntry(date: .now, snapshot: ShiftSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ShiftEntry>) -> Void) {
        let entry = ShiftEntry(date: .now, snapshot: ShiftSnapshotStore.load())
        // La app recarga los widgets cada vez que cambia algo; esto es solo un respaldo.
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(15 * 60))))
    }
}

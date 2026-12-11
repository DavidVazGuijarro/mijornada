import WidgetKit
import SwiftUI

struct ShiftEntry: TimelineEntry {
    let date: Date
    let snapshot: ShiftSnapshot
}

struct ShiftProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShiftEntry {
        ShiftEntry(date: .now, snapshot: ShiftSnapshot(isWorking: true, start: .now.addingTimeInterval(-3600), restSeconds: 0, onIncident: false))
    }

    func getSnapshot(in context: Context, completion: @escaping (ShiftEntry) -> Void) {
        completion(ShiftEntry(date: .now, snapshot: ShiftSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ShiftEntry>) -> Void) {
        let entry = ShiftEntry(date: .now, snapshot: ShiftSnapshotStore.load())
        // La app recarga el widget cada vez que cambia el turno; esto es solo un respaldo.
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(15 * 60))))
    }
}

struct ShiftWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ShiftEntry

    private var snapshot: ShiftSnapshot { entry.snapshot }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    if let anchor = snapshot.workedAnchor, snapshot.isWorking {
                        Text(anchor, style: .timer)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .multilineTextAlignment(.center)
                            .padding(4)
                    } else {
                        Image(systemName: "play.fill")
                    }
                }
            case .accessoryInline:
                if let anchor = snapshot.workedAnchor, snapshot.isWorking {
                    Text("Trabajando \(Text(anchor, style: .timer))")
                } else {
                    Text("Sin turno")
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(snapshot.isWorking ? (snapshot.onIncident ? "En incidencia" : "Trabajando") : "Sin turno"))
                        .font(.headline)
                    if let anchor = snapshot.workedAnchor, snapshot.isWorking {
                        Text(anchor, style: .timer)
                            .font(.title3.monospacedDigit())
                    } else {
                        Text("Toca para fichar la entrada")
                            .font(.caption)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 6) {
                    Label(LocalizedStringKey(snapshot.isWorking ? (snapshot.onIncident ? "En incidencia" : "Trabajando") : "Sin turno"),
                          systemImage: snapshot.isWorking ? "clock.fill" : "moon.zzz")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(snapshot.isWorking ? Color.green : Color.secondary)
                    if let anchor = snapshot.workedAnchor, snapshot.isWorking {
                        Text(anchor, style: .timer)
                            .font(.system(.title, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                        Text("Toca para fichar la salida")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Spacer(minLength: 0)
                        Text("Toca para fichar la entrada")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .widgetURL(URL(string: "mijornada://toggle"))
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct ShiftWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ShiftWidget", provider: ShiftProvider()) { entry in
            ShiftWidgetView(entry: entry)
        }
        .configurationDisplayName("Jornada")
        .description("Tiempo trabajado y acceso rápido para fichar.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

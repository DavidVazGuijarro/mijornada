import WidgetKit
import SwiftUI

/// Widget pequeño y de pantalla de bloqueo: estado del turno y un botón para fichar.
struct ShiftWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ShiftEntry

    private var snapshot: ShiftSnapshot { entry.snapshot }

    private var title: LocalizedStringKey {
        if !snapshot.isWorking { return "Sin turno" }
        if snapshot.onRest { return "Descansando" }
        return snapshot.onIncident ? "En incidencia" : "Trabajando"
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    if snapshot.isWorking {
                        LiveTime(anchor: snapshot.workedAnchor, fixed: snapshot.workedFrozen ?? 0)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .multilineTextAlignment(.center)
                            .padding(4)
                    } else {
                        Image(systemName: "play.fill")
                    }
                }
            case .accessoryInline:
                if snapshot.isWorking {
                    Text(snapshot.workedAnchor ?? .now, style: .timer)
                } else {
                    Text("Sin turno")
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if snapshot.isWorking {
                        LiveTime(anchor: snapshot.workedAnchor, fixed: snapshot.workedFrozen ?? 0)
                            .font(.title3.monospacedDigit())
                    } else if snapshot.isStartLocked(at: entry.date), let until = snapshot.startLockedUntil {
                        StartLockNote(until: until)
                    } else {
                        Text("Toca para iniciar la jornada").font(.caption)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                Button(intent: ToggleShiftIntent()) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(title, systemImage: snapshot.isWorking ? "clock.fill" : "moon.zzz")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(snapshot.isWorking ? Color.green : Color.secondary)
                        if snapshot.isWorking {
                            LiveTime(anchor: snapshot.workedAnchor, fixed: snapshot.workedFrozen ?? 0)
                                .font(.system(.title, design: .rounded).weight(.semibold))
                                .monospacedDigit()
                            Text("Toca para finalizar la jornada")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Spacer(minLength: 0)
                            if snapshot.isStartLocked(at: entry.date), let until = snapshot.startLockedUntil {
                                StartLockNote(until: until)
                            } else {
                                Text("Toca para iniciar la jornada")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .buttonStyle(.plain)
            }
        }
        .widgetURL(family == .systemSmall ? nil : URL(string: "mijornada://toggle"))
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct ShiftWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ShiftWidget", provider: ShiftProvider()) { entry in
            ShiftWidgetView(entry: entry)
        }
        .configurationDisplayName("Jornada")
        .description("Tiempo trabajado y botón para fichar.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

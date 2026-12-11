import WidgetKit
import SwiftUI

/// Widget mediano: los tres relojes del turno y botones para fichar, descansar y abrir incidencias.
struct DayWidgetView: View {
    let entry: ShiftEntry
    private var snapshot: ShiftSnapshot { entry.snapshot }

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                clock("Trabajado", symbol: "figure.walk",
                      anchor: snapshot.workedAnchor,
                      fixed: snapshot.workedFrozen ?? 0,
                      active: snapshot.isWorking && !snapshot.onRest)
                clock("Descansando", symbol: "cup.and.saucer",
                      anchor: snapshot.restAnchor,
                      fixed: snapshot.restClosed,
                      active: snapshot.onRest)
                clock("Incidencia", symbol: "exclamationmark.bubble",
                      anchor: snapshot.incidentAnchor,
                      fixed: snapshot.incidentClosed,
                      active: snapshot.onIncident)
            }

            if snapshot.isWorking, let end = snapshot.plannedEnd {
                HStack {
                    Text("Fin previsto")
                    Spacer()
                    Text(end, style: .time)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                if snapshot.isWorking {
                    WidgetButton(intent: ToggleShiftIntent(), title: "Finalizar", symbol: "stop.fill", tint: .red)
                    WidgetButton(intent: RestIntent(), title: snapshot.onRest ? "Seguir" : "Descanso", symbol: snapshot.onRest ? "play.fill" : "cup.and.saucer", tint: .blue)
                    WidgetButton(intent: IncidentIntent(), title: snapshot.onIncident ? "Resuelta" : "Incidencia", symbol: "exclamationmark.bubble", tint: .orange)
                } else if snapshot.isStartLocked(at: entry.date), let until = snapshot.startLockedUntil {
                    StartLockNote(until: until)
                        .frame(maxWidth: .infinity)
                } else {
                    WidgetButton(intent: ToggleShiftIntent(), title: "Iniciar jornada", symbol: "play.fill", tint: .green)
                }
                if snapshot.vehicleMode {
                    WidgetButton(
                        intent: BaseIntent(),
                        title: snapshot.inBase ? "Salgo" : "Entro",
                        symbol: snapshot.inBase ? "arrow.up.right.circle" : "arrow.down.left.circle",
                        tint: .indigo
                    )
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func clock(_ title: LocalizedStringKey, symbol: String, anchor: Date?, fixed: Double, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: symbol)
                .font(.caption2)
                .foregroundStyle(active ? Color.primary : Color.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            LiveTime(anchor: anchor, fixed: fixed)
                .font(.system(.callout, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DayWidget", provider: ShiftProvider()) { entry in
            DayWidgetView(entry: entry)
        }
        .configurationDisplayName("Resumen del turno")
        .description("Trabajado, descansando e incidencia, con botones para fichar.")
        .supportedFamilies([.systemMedium])
    }
}

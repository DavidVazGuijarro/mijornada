import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

struct ShiftLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShiftAttributes.self) { context in
            VStack(spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(context.state)).font(.headline)
                        Text(LocalizedStringKey(context.state.onRest ? "Descanso total" : "Tiempo trabajado"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    timer(context.state)
                        .font(.system(.title, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                }
                buttons(context.state)
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.onRest ? "cup.and.saucer.fill" : (context.state.onIncident ? "exclamationmark.bubble" : "clock.fill"))
                }
                DynamicIslandExpandedRegion(.center) {
                    timer(context.state)
                        .font(.system(.title2, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    buttons(context.state)
                }
            } compactLeading: {
                Image(systemName: context.state.onRest ? "cup.and.saucer.fill" : "clock.fill")
            } compactTrailing: {
                timer(context.state)
                    .monospacedDigit()
                    .frame(width: 52)
            } minimal: {
                Image(systemName: context.state.onRest ? "cup.and.saucer.fill" : "clock.fill")
            }
        }
    }

    private func title(_ state: ShiftAttributes.ContentState) -> LocalizedStringKey {
        if state.onRest { return "Descansando" }
        return state.onIncident ? "En incidencia" : "Trabajando"
    }

    @ViewBuilder
    private func timer(_ state: ShiftAttributes.ContentState) -> some View {
        if state.onRest, let anchor = state.restAnchor {
            Text(anchor, style: .timer)
        } else if let anchor = state.workedAnchor {
            Text(anchor, style: .timer)
        } else {
            Text(WFormat.clock(state.workedFrozen))
        }
    }

    private func buttons(_ state: ShiftAttributes.ContentState) -> some View {
        HStack(spacing: 8) {
            WidgetButton(intent: RestIntent(), title: state.onRest ? "Seguir" : "Descanso", symbol: state.onRest ? "play.fill" : "cup.and.saucer", tint: .blue)
            WidgetButton(intent: IncidentIntent(), title: state.onIncident ? "Resuelta" : "Incidencia", symbol: "exclamationmark.bubble", tint: .orange)
            if state.vehicleMode {
                WidgetButton(
                    intent: BaseIntent(),
                    title: state.inBase ? "Salgo" : "Entro",
                    symbol: state.inBase ? "arrow.up.right.circle" : "arrow.down.left.circle",
                    tint: .indigo
                )
            }
            WidgetButton(intent: FinishShiftIntent(), title: "Fin", symbol: "stop.fill", tint: .red)
        }
    }
}

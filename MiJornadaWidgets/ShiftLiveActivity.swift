import ActivityKit
import WidgetKit
import SwiftUI

struct ShiftLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShiftAttributes.self) { context in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(context.state.onIncident ? "En incidencia" : "Trabajando"))
                        .font(.headline)
                    Text("Tiempo trabajado")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(context.state.workedAnchor, style: .timer)
                    .font(.system(.title, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .multilineTextAlignment(.trailing)
            }
            .padding()
            .widgetURL(URL(string: "mijornada://toggle"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.onIncident ? "exclamationmark.bubble" : "clock.fill")
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.workedAnchor, style: .timer)
                        .font(.system(.title2, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(LocalizedStringKey(context.state.onIncident ? "En incidencia" : "Trabajando"))
                        .font(.caption)
                }
            } compactLeading: {
                Image(systemName: "clock.fill")
            } compactTrailing: {
                Text(context.state.workedAnchor, style: .timer)
                    .monospacedDigit()
                    .frame(width: 52)
            } minimal: {
                Image(systemName: "clock.fill")
            }
        }
    }
}

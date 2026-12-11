import WidgetKit
import SwiftUI

/// Calendario de los próximos turnos.
struct ScheduleWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ShiftEntry
    private var days: [UpcomingDay] {
        Array(entry.snapshot.upcoming.prefix(family == .systemLarge ? 7 : 4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Próximos turnos")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if days.isEmpty {
                Text("Abre la app para ver tus turnos.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(days) { day in
                HStack {
                    Text(day.date, format: .dateTime.weekday(.abbreviated).day())
                        .font(.callout.weight(.medium))
                        .frame(width: 70, alignment: .leading)
                    Spacer()
                    label(for: day)
                        .font(.callout)
                        .foregroundStyle(day.kind == "shift" ? Color.primary : Color.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.fill.tertiary, for: .widget)
    }

    @ViewBuilder
    private func label(for day: UpcomingDay) -> some View {
        switch day.kind {
        case "shift":
            if day.startMinutes >= 0, day.endMinutes >= 0 {
                Text("\(WFormat.time(minutes: day.startMinutes)) – \(WFormat.time(minutes: day.endMinutes))")
                    .monospacedDigit()
            } else {
                Text("Turno")
            }
        case "vacation": Text("Vacaciones")
        case "sick": Text("Baja")
        case "holiday": Text("Festivo")
        case "extra": Text("Jornada extra")
        default: Text("Libre")
        }
    }
}

struct ScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ScheduleWidget", provider: ShiftProvider()) { entry in
            ScheduleWidgetView(entry: entry)
        }
        .configurationDisplayName("Próximos turnos")
        .description("Tus turnos y días libres de la semana.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

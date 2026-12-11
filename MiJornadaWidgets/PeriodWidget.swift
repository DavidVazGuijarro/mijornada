import WidgetKit
import SwiftUI

/// Horas acumuladas de la semana y del mes frente a las esperadas.
struct PeriodWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ShiftEntry
    private var snapshot: ShiftSnapshot { entry.snapshot }

    var body: some View {
        Group {
            if family == .systemMedium {
                HStack(spacing: 16) {
                    block("Semana", worked: snapshot.weekWorked, expected: snapshot.weekExpected, balance: nil)
                    block("Mes", worked: snapshot.monthWorked, expected: snapshot.monthExpected, balance: snapshot.monthBalance)
                }
            } else {
                block("Semana", worked: snapshot.weekWorked, expected: snapshot.weekExpected, balance: nil)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func block(_ title: LocalizedStringKey, worked: Double, expected: Double, balance: Double?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(WFormat.hm(worked))
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            ProgressView(value: min(1, expected > 0 ? worked / expected : 0))
                .tint(worked >= expected && expected > 0 ? .green : .accentColor)
            HStack(spacing: 4) {
                Text("de")
                Text(WFormat.hm(expected))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            if let balance {
                HStack(spacing: 4) {
                    Text("Saldo")
                    Text(WFormat.signed(balance))
                        .foregroundStyle(balance >= 0 ? Color.green : Color.orange)
                }
                .font(.caption2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PeriodWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PeriodWidget", provider: ShiftProvider()) { entry in
            PeriodWidgetView(entry: entry)
        }
        .configurationDisplayName("Semana y mes")
        .description("Horas trabajadas frente a las esperadas y saldo del mes.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

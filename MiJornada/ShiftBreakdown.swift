import SwiftUI

/// Desglose del turno con las mismas categorías que la app de la empresa (Moove): Efectiva, Presencia,
/// Incidencia vehículo, Sin vehículo, Repos + limpieza, Descanso y Fuera de zona.
/// Es una estimación propia para poder contrastar sus gráficos con tus datos reales.
struct ShiftBreakdown: Equatable {
    /// Crédito fijo de "Repos + limpieza" por turno.
    static let cleaningCredit: TimeInterval = 20 * 60

    var presence: TimeInterval = 0
    var effective: TimeInterval = 0
    var vehicleIncident: TimeInterval = 0
    var noVehicle: TimeInterval = 0
    var cleaning: TimeInterval = 0
    var rest: TimeInterval = 0
    var outsideZone: TimeInterval = 0

    static func compute(
        entries: [TimeEntry],
        rests: [Stop],
        incidents: [Incident],
        baseEvents: [BaseEvent],
        outsideZone: TimeInterval,
        isVehicle: Bool,
        now: Date
    ) -> ShiftBreakdown {
        func length(_ start: Date, _ end: Date?) -> TimeInterval { max(0, (end ?? now).timeIntervalSince(start)) }

        var result = ShiftBreakdown()
        result.presence = entries.reduce(0) { $0 + length($1.start, $1.end) }
        guard result.presence > 0 else { return result }
        result.rest = rests.reduce(0) { $0 + length($1.start, $1.end) }
        result.vehicleIncident = incidents.reduce(0) { $0 + length($1.start, $1.end) }
        result.outsideZone = max(0, outsideZone)

        // Sin vehículo: desde que empieza el turno hasta la primera salida de base con el coche asignado.
        if isVehicle, let first = entries.map(\.start).min() {
            let departure = baseEvents
                .filter { !$0.isZone && $0.leaving && $0.time >= first }
                .map(\.time)
                .min()
            if let departure {
                result.noVehicle = max(0, departure.timeIntervalSince(first))
            } else if entries.contains(where: { $0.end == nil }) {
                result.noVehicle = max(0, now.timeIntervalSince(first))
            }
        }
        result.cleaning = min(cleaningCredit, result.presence)
        let others = result.rest + result.vehicleIncident + result.noVehicle + result.cleaning + result.outsideZone
        result.effective = max(0, result.presence - others)
        return result
    }
}

/// Tarjeta con el desglose, una barra por categoría.
struct ShiftBreakdownCard: View {
    let breakdown: ShiftBreakdown

    private struct Row: Identifiable {
        let id: Int
        let title: LocalizedStringKey
        let value: TimeInterval
        let tint: Color
    }

    private var rows: [Row] {
        [
            Row(id: 0, title: "Efectiva", value: breakdown.effective, tint: .green),
            Row(id: 1, title: "Presencia", value: breakdown.presence, tint: MJ.accent),
            Row(id: 2, title: "Incidencia vehículo", value: breakdown.vehicleIncident, tint: .orange),
            Row(id: 3, title: "Sin vehículo", value: breakdown.noVehicle, tint: .gray),
            Row(id: 4, title: "Repos. + limpieza", value: breakdown.cleaning, tint: .teal),
            Row(id: 5, title: "Descanso", value: breakdown.rest, tint: .yellow),
            Row(id: 6, title: "Fuera de zona", value: breakdown.outsideZone, tint: .red)
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MJTitle("Desglose del turno", systemImage: "chart.bar.doc.horizontal")
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(row.title).font(.callout)
                        Spacer()
                        Text(Fmt.hm(row.value)).font(.callout.weight(.semibold)).monospacedDigit()
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.primary.opacity(0.07))
                            Capsule()
                                .fill(row.tint.gradient)
                                .frame(width: breakdown.presence > 0 ? max(0, proxy.size.width * min(1, row.value / breakdown.presence)) : 0)
                        }
                    }
                    .frame(height: 6)
                }
            }
            Text("Estimación con las categorías de la app de la empresa, para contrastarlas. Repos. + limpieza se cuenta como un crédito fijo de 20 min por turno.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .mjCardBackground()
    }
}

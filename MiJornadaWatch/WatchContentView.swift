import SwiftUI

struct WatchContentView: View {
    @EnvironmentObject private var model: WatchModel
    private var snapshot: ShiftSnapshot { model.snapshot }

    private var title: LocalizedStringKey {
        if !snapshot.isWorking { return "Sin turno" }
        if snapshot.onRest { return "Descansando" }
        return snapshot.onIncident ? "En incidencia" : "Trabajando"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(snapshot.isWorking ? Color.green : Color.secondary)

                if snapshot.isWorking {
                    if let anchor = snapshot.onRest ? snapshot.restAnchor : snapshot.workedAnchor {
                        Text(anchor, style: .timer)
                            .font(.system(.title2, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                    } else {
                        Text(clock(snapshot.workedFrozen ?? 0))
                            .font(.system(.title2, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                    }
                }

                if snapshot.isStartLocked(at: Date()), let until = snapshot.startLockedUntil {
                    HStack(spacing: 4) {
                        Text("Podrás iniciar a las")
                        Text(until, style: .time)
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                } else {
                    Button {
                        model.send(.toggle)
                    } label: {
                        Label(snapshot.isWorking ? "Finalizar jornada" : "Iniciar jornada", systemImage: snapshot.isWorking ? "stop.fill" : "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(snapshot.isWorking ? .red : .green)
                }

                if snapshot.vehicleMode {
                    Button {
                        model.send(snapshot.inBase ? .baseLeave : .baseEnter)
                    } label: {
                        Label(snapshot.inBase ? "Salgo de base" : "Entro en base", systemImage: snapshot.inBase ? "arrow.up.right.circle" : "arrow.down.left.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(.indigo)
                }

                if snapshot.isWorking {
                    Button {
                        model.send(.rest)
                    } label: {
                        Label(snapshot.onRest ? "Seguir" : "Descanso", systemImage: snapshot.onRest ? "play.fill" : "cup.and.saucer")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(.blue)

                    Button {
                        model.send(snapshot.onIncident ? .incidentEnd : .incident)
                    } label: {
                        Label(snapshot.onIncident ? "Resuelta" : "Incidencia", systemImage: "exclamationmark.bubble")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(.orange)
                }
            }
        }
    }

    private func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let m = (total % 3600) / 60
        let s = total % 60
        return "\(total / 3600):\(m < 10 ? "0" : "")\(m):\(s < 10 ? "0" : "")\(s)"
    }
}

#Preview("Trabajando") {
    let model = WatchModel()
    model.snapshot.isWorking = true
    model.snapshot.start = .now.addingTimeInterval(-2 * 3600)
    return WatchContentView().environmentObject(model)
}

#Preview("Sin turno") {
    WatchContentView().environmentObject(WatchModel())
}

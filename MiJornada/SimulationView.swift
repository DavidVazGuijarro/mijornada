#if DEBUG
import SwiftUI
import SwiftData
import CoreLocation

/// Panel de simulación (solo en compilaciones Debug, también en Mac). Dispara los mismos eventos que
/// generaría el iPhone al moverte (llegar a la base, salir, parar, entrar en una zona...) y las órdenes
/// que llegarían desde un widget, la isla dinámica o el reloj, para poder probar todo sin salir a la calle.
struct SimulationView: View {
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var pro: ProStore
    @AppStorage(ProStore.debugForceKey) private var forcePro = false
    @State private var message: String?

    private let farAway = CLLocationCoordinate2D(latitude: 40.4168, longitude: -3.7038)

    var body: some View {
        Form {
            Section {
                Toggle("Forzar Pro (solo pruebas)", isOn: $forcePro)
                    .onChange(of: forcePro) { pro.debugSetForced(forcePro) }
            } footer: {
                Text("Activa todo lo de Pro sin comprar. La sincronización con iCloud solo se activa al reiniciar la app.")
            }

            Section {
                Button("Pedir permiso de notificaciones") {
                    Task {
                        let ok = await Reminders.requestAuthorization()
                        say(ok ? L("Notificaciones permitidas.") : L("Notificaciones denegadas: actívalas en Ajustes del sistema."))
                    }
                }
            } header: {
                Text("Antes de empezar")
            } footer: {
                Text("Los avisos con botones (Sí, he acabado; Fue descanso...) salen como notificaciones normales y se pueden pulsar.")
            }

            Section {
                Button("Activar el modo conductor") {
                    UserDefaults.standard.set("vehicle", forKey: Prefs.workPlace)
                    ShiftSync.refresh(context)
                    say(L("Modo conductor activado."))
                }
                Button("Comprobar el inicio automático ahora") {
                    let started = PlaceEvents.reconcileStart(context) != nil
                    say(started ? L("Turno iniciado a la hora de inicio.") : L("No se inicia: hace falta estar en base, haber llegado cerca de la hora de inicio y que ya sea la hora."))
                }
            } header: {
                Text("Modo y comprobaciones")
            } footer: {
                Text("Para probar el inicio automático: pon la hora de inicio unos minutos más tarde de la actual en Ajustes, pulsa Llegar a la base y espera a esa hora con la app abierta.")
            }

            Section("Base y turno") {
                Button("Llegar a la base") {
                    PlaceEvents.enter(place: L("Base (simulada)"))
                    say(L("Llegada a la base simulada."))
                }
                Button("Salir de la base") {
                    PlaceEvents.exit(place: L("Base (simulada)"))
                    say(L("Salida de la base simulada."))
                }
            }

            Section("Paradas y zonas") {
                Button("Parada larga de 12 min (acaba de terminar)") {
                    let now = Date()
                    let ok = PlaceEvents.visit(arrival: now.addingTimeInterval(-12 * 60), departure: now, coordinate: farAway)
                    say(ok ? L("Parada creada: mira la notificación.") : L("No se creó: hace falta un turno abierto y el modo conductor."))
                }
                Button("Entrar en la zona de trabajo") {
                    PlaceEvents.zone(WorkPlace(name: L("Zona (simulada)"), lat: 0, lon: 0, radius: 10_000, isZone: true), entering: true)
                    say(L("Entrada en la zona simulada (solo se anota con turno abierto)."))
                }
                Button("Inicio o fin de servicio activo") {
                    ClockService.toggleService(context)
                    say(L("Servicio activo alternado (solo con turno abierto)."))
                }
                Button("Inicio o fin de viaje") {
                    if ClockService.openTrips(context).isEmpty {
                        ClockService.startTrip(context)
                        say("Viaje iniciado (solo con turno abierto).")
                    } else {
                        ClockService.finishTrip(context)
                        say("Viaje terminado.")
                    }
                }
                Button("Añadir viaje de ejemplo") {
                    let now = Date()
                    let trip = Trip(start: now.addingTimeInterval(-1500), end: now, points: SampleTrip.make(end: now))
                    context.insert(trip)
                    try? context.save()
                    say("Viaje de ejemplo añadido.")
                }
                Button("Pulsar Vuelta a zona de trabajo") {
                    ClockService.startReturn(context)
                    say(L("Regreso a la zona iniciado (solo con turno abierto)."))
                }
                Button("Salir de la zona de trabajo") {
                    PlaceEvents.zone(WorkPlace(name: L("Zona (simulada)"), lat: 0, lon: 0, radius: 10_000, isZone: true), entering: false)
                    say(L("Salida de la zona simulada (solo se anota con turno abierto)."))
                }
            }

            Section {
                orderButton("Orden: fichar entrada o salida", .toggle)
                orderButton("Orden: empezar o terminar descanso", .rest)
                orderButton("Orden: abrir o cerrar incidencia", .incident)
                orderButton("Orden: entro en base", .baseEnter)
                orderButton("Orden: salgo de base", .baseLeave)
                orderButton("Orden: fin de jornada", .finish)
            } header: {
                Text("Órdenes de widget, isla dinámica y reloj")
            } footer: {
                Text("Pasan por la misma cola que usarían los widgets y el reloj, con su hora exacta.")
            }

            Section {
                Button("Cargar una semana de ejemplo") { seedWeek() }
                Button("Borrar los datos de ejemplo", role: .destructive) { clearSeed() }
            } header: {
                Text("Datos de ejemplo")
            } footer: {
                Text("Los de ejemplo llevan la marca [sim] y solo se borran esos.")
            }

            if let message {
                Section { Text(message).font(.footnote) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Simulación")
    }

    private func orderButton(_ title: LocalizedStringKey, _ kind: ShiftCommand.Kind) -> some View {
        Button(title) {
            Task {
                await ShiftIntentRunner.run(kind)
                say(L("Orden aplicada."))
            }
        }
    }

    private func say(_ text: String) { message = text }

    /// Una semana con tu turno (20:00 a 05:00, descanso a mitad, una incidencia y una parada).
    private func seedWeek() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        for offset in 1...5 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                  let start = calendar.date(byAdding: .minute, value: 19 * 60 + 40, to: day),
                  let end = calendar.date(byAdding: .minute, value: 24 * 60 + 5 * 60 + 11, to: day) else { continue }
            context.insert(TimeEntry(start: start, end: end, note: "[sim]"))
            context.insert(BaseEvent(time: start, leaving: false, place: L("Base (simulada)")))
            context.insert(BaseEvent(time: start.addingTimeInterval(23 * 60), leaving: true, place: L("Base (simulada)")))
            context.insert(Stop(start: start.addingTimeInterval(4 * 3600), end: start.addingTimeInterval(4 * 3600 + 25 * 60), kind: "rest", note: "[sim]"))
            if offset % 2 == 0 {
                context.insert(Incident(start: start.addingTimeInterval(6 * 3600), end: start.addingTimeInterval(6 * 3600 + 40 * 60), text: "[sim] Aviso en el coche"))
            }
            context.insert(BaseEvent(time: end.addingTimeInterval(-4 * 60), leaving: false, place: L("Base (simulada)")))
        }
        try? context.save()
        ShiftSync.refresh(context)
        say(L("Semana de ejemplo cargada."))
    }

    private func clearSeed() {
        for item in (try? context.fetch(FetchDescriptor<TimeEntry>())) ?? [] where item.note == "[sim]" { context.delete(item) }
        for item in (try? context.fetch(FetchDescriptor<Stop>())) ?? [] where item.note == "[sim]" { context.delete(item) }
        for item in (try? context.fetch(FetchDescriptor<Incident>())) ?? [] where item.text.hasPrefix("[sim]") { context.delete(item) }
        for item in (try? context.fetch(FetchDescriptor<BaseEvent>())) ?? [] where item.place == L("Base (simulada)") { context.delete(item) }
        try? context.save()
        ShiftSync.refresh(context)
        say(L("Datos de ejemplo borrados."))
    }
}

/// Recorrido sintético para probar la pantalla de viajes sin salir a la calle.
enum SampleTrip {
    static func make(end: Date) -> [TripPoint] {
        var result: [TripPoint] = []
        var lat = 41.4300, lon = 2.2150
        var t = end.timeIntervalSinceReferenceDate - 1500
        for step in 0..<150 {
            let stopped = (60..<75).contains(step)
            let speed = stopped ? 0.0 : 8 + 6 * sin(Double(step) / 9)
            if !stopped {
                lat += speed * 10 * 0.8e-5 / 10 * 0.9
                lon += speed * 10 * 0.5e-5 / 10
            }
            result.append(TripPoint(t: t, lat: lat, lon: lon, speed: speed, acc: 5).rounded())
            t += 10
        }
        return result
    }
}
#endif

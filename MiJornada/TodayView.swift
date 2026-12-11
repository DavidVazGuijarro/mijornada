import SwiftUI
import SwiftData

/// Envoltorio que reconstruye la pantalla cuando cambia el día.
struct TodayView: View {
    @State private var today = Calendar.current.startOfDay(for: Date())
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TodayContent(day: today)
            .id(today)
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                refreshDay()
            }
            .onChange(of: scenePhase) {
                if scenePhase == .active { refreshDay() }
            }
    }

    private func refreshDay() {
        let now = Calendar.current.startOfDay(for: Date())
        if now != today { today = now }
    }
}

/// Hora de un tramo; añade "+1" si la salida es otro día (turnos de noche).
struct EntryTimes: View {
    let entry: TimeEntry

    var body: some View {
        HStack(spacing: 4) {
            Text(entry.start, style: .time)
            Text("–")
            if let end = entry.end {
                Text(end, style: .time)
                if let label = nextDayLabel(end) {
                    Text(label).font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("en curso").foregroundStyle(.green)
            }
        }
    }

    private func nextDayLabel(_ end: Date) -> String? {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: entry.start), to: calendar.startOfDay(for: end)).day ?? 0
        return days > 0 ? "+\(days)" : nil
    }
}

private struct TodayContent: View {
    let day: Date

    @Environment(\.modelContext) private var context
    private let reader = RulesReader()

    @Query private var recentEntries: [TimeEntry]
    @Query private var marks: [DayMark]
    @Query(filter: #Predicate<TimeEntry> { $0.end == nil }, sort: \TimeEntry.start)
    private var openEntries: [TimeEntry]

    @Query(filter: #Predicate<Incident> { $0.end == nil }, sort: \Incident.start)
    private var openIncidents: [Incident]
    @Query private var recentIncidents: [Incident]

    @Query(filter: #Predicate<Stop> { $0.end == nil && $0.kind == "rest" })
    private var openRests: [Stop]
    @Query private var recentBase: [BaseEvent]
    @Query private var recentStops: [Stop]

    @State private var editing: DaySelection?
    @State private var showIncidentComposer = false

    init(day: Date) {
        self.day = day
        let calendar = Calendar.current
        let from = calendar.date(byAdding: .day, value: -2, to: day) ?? day.addingTimeInterval(-172_800)
        _recentEntries = Query(
            filter: #Predicate<TimeEntry> { $0.start >= from },
            sort: \TimeEntry.start
        )
        _marks = Query(filter: #Predicate<DayMark> { $0.day >= from })
        _recentStops = Query(filter: #Predicate<Stop> { $0.start >= from }, sort: \Stop.start)
        _recentBase = Query(filter: #Predicate<BaseEvent> { $0.time >= from }, sort: \BaseEvent.time)
        _recentIncidents = Query(filter: #Predicate<Incident> { $0.start >= from }, sort: \Incident.start)
    }

    private var rules: WorkRules { reader.rules }
    private var isWorking: Bool { !openEntries.isEmpty }

    /// Día del turno que se muestra: el del turno en curso (aunque empezara ayer) o, si no hay, hoy.
    private var focusDay: Date {
        if let open = openEntries.first {
            return Calendar.current.startOfDay(for: open.start)
        }
        return day
    }

    private var focusEntries: [TimeEntry] {
        let calendar = Calendar.current
        return recentEntries.filter { calendar.startOfDay(for: $0.start) == focusDay }
    }

    private var focusMark: DayKind? {
        let calendar = Calendar.current
        return marks.first { calendar.startOfDay(for: $0.day) == focusDay }?.kind
    }

    /// Un turno abierto desde hace demasiado tiempo (probablemente se olvidó fichar la salida).
    private var forgottenEntry: TimeEntry? {
        openEntries.first { Date().timeIntervalSince($0.start) > 16 * 3600 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    content(now: timeline.date)
                }
                .padding()
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Hoy")
            .sheet(item: $editing) { selection in
                DayDetailView(day: selection.date)
            }
            .sheet(isPresented: $showIncidentComposer) {
                IncidentComposer()
            }
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let figures = Calc.dayFigures(day: focusDay, entries: focusEntries, rules: rules, now: now, calendar: .current)
        let expected = rules.expected(on: focusDay, mark: focusMark)

        VStack(spacing: 24) {
            Text(headerTitle)
                .font(.title3)
                .foregroundStyle(.secondary)

            if let old = forgottenEntry {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                    Text("Llevas más de 16 horas con un turno abierto. ¿Olvidaste fichar la salida?")
                        .font(.footnote)
                    Spacer()
                    Button("Corregir") {
                        editing = DaySelection(date: Calendar.current.startOfDay(for: old.start))
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.15)))
            }

            Button(action: toggle) {
                VStack(spacing: 6) {
                    Image(systemName: isWorking ? "stop.fill" : "play.fill")
                        .font(.system(size: 40))
                    Text(isWorking ? LocalizedStringKey("Salir") : LocalizedStringKey("Entrar"))
                        .font(.title2.bold())
                }
                .frame(width: 180, height: 180)
                .foregroundStyle(.white)
                .background(Circle().fill(isWorking ? Color.red : Color.green))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isWorking ? L("Fichar salida") : L("Fichar entrada"))

            if isWorking {
                Button {
                    ClockService.toggleRest(context)
                } label: {
                    if openRests.isEmpty {
                        Label("Empezar descanso", systemImage: "cup.and.saucer")
                    } else {
                        Label("Terminar descanso", systemImage: "play.circle")
                    }
                }
                .buttonStyle(.bordered)
            }

            VStack(spacing: 4) {
                Text(Fmt.clock(figures.registered))
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(statusLine(worked: figures.worked, expected: expected))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                detailLine(figures: figures)
            }

            clocksSection(now: now)

            incidentsSection

            baseSection

            stopsSection(now: now)

            entriesSection(now: now)

            Button {
                editing = DaySelection(date: focusDay)
            } label: {
                Label("Editar el día", systemImage: "pencil")
            }
        }
    }

    private var focusStops: [Stop] {
        let from = Calendar.current.startOfDay(for: focusDay)
        let to = from.addingTimeInterval(30 * 3600)
        return recentStops.filter { $0.start >= from && $0.start < to }
    }

    @ViewBuilder
    private func clocksSection(now: Date) -> some View {
        let clocks = ShiftClocks.compute(entries: focusEntries, stops: focusStops, incidents: focusIncidents, now: now)
        if clocks.registered > 0 {
            VStack(spacing: 8) {
                clockRow("Tiempo trabajado", clocks.worked, systemImage: "figure.walk")
                clockRow("Descansando", clocks.rest, systemImage: "cup.and.saucer")
                clockRow("En incidencia", clocks.incident, systemImage: "exclamationmark.bubble")
                if clocks.pending > 0 {
                    clockRow("Paradas sin clasificar", clocks.pending, systemImage: "questionmark.circle")
                }
                Text("El tiempo en incidencia cuenta como trabajado. Las paradas sin clasificar cuentan como trabajado hasta que indiques si fueron descanso.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding()
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.1)))
        }
    }

    private func clockRow(_ title: LocalizedStringKey, _ seconds: TimeInterval, systemImage: String) -> some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            Text(Fmt.clock(seconds))
                .font(.system(.body, design: .rounded).weight(.semibold))
                .monospacedDigit()
        }
    }

    @ViewBuilder
    private func stopsSection(now: Date) -> some View {
        let stops = focusStops
        if !stops.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Paradas largas")
                    .font(.headline)
                ForEach(stops) { stop in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("\(stop.start.formatted(date: .omitted, time: .standard)) – \((stop.end ?? now).formatted(date: .omitted, time: .standard))")
                                .monospacedDigit()
                            Spacer()
                            Text(Fmt.clock(stop.duration(at: now)))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                        HStack {
                            if stop.kind == "rest" {
                                Label("Descanso", systemImage: "cup.and.saucer")
                            } else if stop.kind == "work" {
                                Label("Trabajo", systemImage: "briefcase")
                            } else {
                                Label("Sin clasificar", systemImage: "questionmark.circle")
                            }
                            Spacer()
                            Menu {
                                Button("Fue descanso") { stop.kind = "rest"; try? context.save(); ShiftSync.refresh(context) }
                                Button("Era trabajo") { stop.kind = "work"; try? context.save(); ShiftSync.refresh(context) }
                                Button("Eliminar", role: .destructive) { context.delete(stop); try? context.save() }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        if !stop.note.isEmpty {
                            Text(stop.note).font(.caption)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.1)))
        }
    }

    private var focusBase: [BaseEvent] {
        let calendar = Calendar.current
        let from = calendar.startOfDay(for: focusDay)
        let to = from.addingTimeInterval(30 * 3600)   // hasta las 06:00 del día siguiente
        return recentBase.filter { $0.time >= from && $0.time < to }
    }

    @ViewBuilder
    private var baseSection: some View {
        let events = focusBase
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Movimientos de base")
                    .font(.headline)
                ForEach(events) { event in
                    HStack {
                        Image(systemName: event.leaving ? "arrow.up.right.circle" : "arrow.down.left.circle")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 0) {
                            if event.isZone {
                                Text(event.leaving ? LF("Salida de la zona %@", event.place) : LF("Entrada en la zona %@", event.place))
                            } else if event.leaving {
                                Text("Salida de base")
                            } else {
                                Text("Vuelta a base")
                            }
                            if !event.isZone && !event.place.isEmpty {
                                Text(event.place).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(event.time.formatted(date: .omitted, time: .standard))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    if !event.note.isEmpty {
                        Text(event.note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.1)))
        }
    }

    private var focusIncidents: [Incident] {
        let calendar = Calendar.current
        return recentIncidents.filter { calendar.startOfDay(for: $0.start) == focusDay }
    }

    @ViewBuilder
    private var incidentsSection: some View {
        VStack(spacing: 10) {
            ForEach(openIncidents) { incident in
                VStack(alignment: .leading, spacing: 8) {
                    Label("Incidencia en curso", systemImage: "exclamationmark.bubble")
                        .font(.headline)
                        .foregroundStyle(.orange)
                    Text(incident.text)
                        .font(.callout)
                    Text(LF("Desde las %@", incident.start.formatted(date: .omitted, time: .shortened)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button {
                        incident.end = Date()
                        try? context.save()
                        ShiftSync.refresh(context)
                    } label: {
                        Label("Fin de la incidencia", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.12)))
            }

            Button {
                showIncidentComposer = true
            } label: {
                Label("Registrar una incidencia", systemImage: "exclamationmark.bubble")
            }
            .buttonStyle(.bordered)

            let resolved = focusIncidents.filter { !$0.isOpen }
            if !resolved.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Incidencias resueltas")
                        .font(.headline)
                    ForEach(resolved) { incident in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(incident.text).font(.callout)
                            if let end = incident.end {
                                Text("\(incident.start.formatted(date: .omitted, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.1)))
            }
        }
    }

    private var headerTitle: String {
        let label = focusDay.formatted(.dateTime.weekday(.wide).day().month(.wide)).firstLetterUppercased
        if focusDay != day { return LF("Turno del %@", label) }
        return label
    }

    @ViewBuilder
    private func detailLine(figures: (worked: TimeInterval, registered: TimeInterval, night: TimeInterval, isOpen: Bool)) -> some View {
        let unpaid = max(0, figures.registered - figures.worked)
        if figures.registered > 0, figures.worked != figures.registered || figures.night > 0 {
            VStack(spacing: 2) {
                Text(LF("Pagado: %@", Fmt.hm(figures.worked)))
                if figures.night > 0 {
                    Text(LF("Nocturnas: %@", Fmt.hm(figures.night)))
                }
                if unpaid > 0 {
                    Text(LF("Sin retribuir: %@", Fmt.hm(unpaid)))
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    private func statusLine(worked: TimeInterval, expected: TimeInterval) -> String {
        if let mark = focusMark { return LF("Día marcado: %@", mark.title) }
        if expected == 0 { return L("Este día no es laborable") }
        let remaining = expected - worked
        if remaining > 0 { return LF("Te faltan %@", Fmt.hm(remaining)) }
        return LF("Jornada completada · %@ de más", Fmt.signed(-remaining))
    }

    @ViewBuilder
    private func entriesSection(now: Date) -> some View {
        if !focusEntries.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Fichajes del turno")
                    .font(.headline)
                ForEach(focusEntries) { entry in
                    HStack {
                        EntryTimes(entry: entry)
                        Spacer()
                        Text(Fmt.hm(entry.duration(at: now)))
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.1)))
        }
    }

    @MainActor
    private func toggle() {
        ClockService.toggle(context)
    }
}

/// Pantalla para escribir qué ha pasado. La incidencia queda abierta hasta que pulses "Fin de la incidencia".
struct IncidentComposer: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("¿Qué ha pasado?", text: $text, axis: .vertical)
                        .lineLimit(4...10)
                } footer: {
                    Text("Se guarda con la hora de inicio. Cuando se resuelva, pulsa Fin de la incidencia en la pantalla Hoy.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Nueva incidencia")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        context.insert(Incident(start: Date(), text: trimmed))
                        try? context.save()
                        ShiftSync.refresh(context)
                        try? context.save()
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 300)
        #endif
    }
}

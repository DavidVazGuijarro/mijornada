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
    #if os(iOS)
    @ObservedObject private var geofence = GeofenceManager.shared
    @AppStorage(Prefs.geofenceOn) private var geofenceOn = false
    #endif

    @Query private var recentEntries: [TimeEntry]
    @Query private var marks: [DayMark]
    @State private var earlyStart: EarlyStart?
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
    @State private var target: EditTarget?
    @AppStorage(Prefs.workPlace) private var workPlace = "fixed"
    private let ticker = Timer.publish(every: 20, on: .main, in: .common).autoconnect()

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
    private var isVehicle: Bool { workPlace == "vehicle" }

    /// El último movimiento de base conocido fue una llegada.
    private var inBase: Bool {
        guard let last = recentBase.last(where: { !$0.isZone }) else { return false }
        return !last.leaving
    }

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
                .frame(maxWidth: 1040)
                .frame(maxWidth: .infinity)
            }
            .mjPageBackground()
            .navigationTitle("Hoy")
            .mjSheet(item: $editing) { selection in
                DayDetailView(day: selection.date)
            }
            .mjSheet(isPresented: $showIncidentComposer) {
                IncidentComposer()
            }
            .mjSheet(item: $earlyStart) { early in
                EarlyStartSheet(early: early)
            }
            .mjSheet(item: $target) { item in
                RecordEditorSheet(target: item)
            }
            .onAppear { PlaceEvents.reconcileStart(context) }
            .onReceive(ticker) { _ in PlaceEvents.reconcileStart(context) }
            .onReceive(NotificationCenter.default.publisher(for: .mjStartShiftDo)) { _ in toggle() }
            .onReceive(NotificationCenter.default.publisher(for: .mjNewRecordDo)) { _ in target = .newEntry(Date()) }
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let figures = Calc.dayFigures(day: focusDay, entries: focusEntries, rules: rules, rests: focusStops, now: now, calendar: .current)
        let expected = rules.expected(on: focusDay, mark: focusMark)
        let zoneTimes = ZoneTime.figures(
            day: focusDay, entries: focusEntries, rules: rules, rests: focusStops,
            outside: ZoneTime.periods(recentBase, now: now),
            services: ZoneTime.serviceIntervals(recentStops, now: now),
            now: now
        )

        let primary = VStack(spacing: 24) {
            Text(headerTitle)
                .font(.title3)
                .foregroundStyle(.secondary)

            autoWarning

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
                .mjCardBackground(tint: .orange)
            }

            let lock = isWorking ? nil : ClockService.startLockedUntil(context, now: now)

            let progress = expected > 0 ? min(1, max(0, figures.worked / expected)) : 0
            let heroFill = isWorking ? MJ.working : (lock == nil ? MJ.ready : MJ.locked)
            let heroGlow: Color = isWorking ? .red : (lock == nil ? .green : .gray)

            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(heroFill, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.6), value: progress)

                Button(action: toggle) {
                    VStack(spacing: 6) {
                        Image(systemName: isWorking ? "stop.fill" : "play.fill")
                            .font(.system(size: 40))
                        Text(isWorking ? LocalizedStringKey("Finalizar jornada") : LocalizedStringKey("Iniciar jornada"))
                            .font(.title3.bold())
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.7)
                            .padding(.horizontal, 16)
                    }
                    .frame(width: 176, height: 176)
                    .foregroundStyle(.white)
                    .background(Circle().fill(heroFill))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.25), lineWidth: 1.5))
                    .shadow(color: heroGlow.opacity(lock == nil ? 0.4 : 0.15), radius: 18, y: 8)
                }
                .buttonStyle(HeroPressStyle())
                .disabled(lock != nil)
                .accessibilityLabel(isWorking ? L("Fichar salida") : L("Fichar entrada"))
            }
            .frame(width: 214, height: 214)

            if let lock {
                VStack(spacing: 2) {
                    Text(LF("Jornada cerrada. Podrás iniciar la siguiente a las %@.", lock.formatted(date: .omitted, time: .shortened)))
                        .font(.footnote)
                    Text("Si necesitas registrar algo antes, usa Añadir un registro.")
                        .font(.caption2)
                }
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            }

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
                .buttonBorderShape(.capsule)
                .controlSize(.large)
            }

            baseButtons

            VStack(spacing: 4) {
                Text(Fmt.clock(figures.registered))
                    .font(.system(size: 52, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(statusLine(worked: figures.worked, expected: expected))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                detailLine(figures: figures)
                zoneSummary(figures: figures, zone: zoneTimes)
            }
        }

        let secondary = VStack(spacing: 24) {
            clocksSection(now: now)

            let breakdown = ShiftBreakdown.compute(
                entries: focusEntries, rests: focusStops.filter { $0.kind == "rest" }, incidents: focusIncidents,
                baseEvents: focusBase, outsideZone: zoneTimes.outside, isVehicle: isVehicle, now: now
            )
            if isVehicle && breakdown.presence > 0 {
                ShiftBreakdownCard(breakdown: breakdown)
            }

            lateReasonCards

            zoneSection(now: now)

            TripSection(isVehicle: isVehicle, isWorking: isWorking)

            incidentsSection

            baseSection

            stopsSection(now: now)

            entriesSection(now: now)

            VStack(spacing: 10) {
                AddRecordMenu(defaultDate: Date(), vehicleMode: isVehicle, target: $target)
                Button {
                    editing = DaySelection(date: focusDay)
                } label: {
                    ActionTile(title: "Editar el día", systemImage: "pencil", tint: .teal)
                }
                .buttonStyle(.plain)
            }
        }

        // Con ventana ancha (Mac, iPad): el botón y el contador a la izquierda y el detalle a la derecha.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 28) {
                primary.padding(24).frame(width: 440).mjCardBackground()
                secondary.frame(maxWidth: .infinity)
            }
            .frame(minWidth: 860)

            VStack(spacing: 20) {
                primary.padding(20).frame(maxWidth: .infinity).mjCardBackground()
                secondary
            }
            .frame(maxWidth: 520)
        }
    }

    // MARK: - Modo conductor

    /// Aviso cuando la detección automática de base no puede funcionar por falta de permiso.
    @ViewBuilder
    private var autoWarning: some View {
        #if os(iOS)
        if geofenceOn && !geofence.isAlways {
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "location.slash.fill").foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("La detección automática de base no está activa").font(.footnote.weight(.semibold))
                        Text("Concede la ubicación «Siempre» en los Ajustes de iOS para que anote tus llegadas y salidas.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                }
                .padding(12)
                .mjCardBackground(tint: .orange)
            }
            .buttonStyle(.plain)
        }
        #endif
    }

    @ViewBuilder
    private var baseButtons: some View {
        if isVehicle {
            HStack(spacing: 10) {
                Button {
                    PlaceEvents.enter(place: PlaceEvents.defaultBaseName())
                } label: {
                    Label("Entro en base", systemImage: "arrow.down.left.circle")
                }
                .buttonStyle(BaseButtonStyle(active: !inBase))

                Button {
                    PlaceEvents.exit(place: PlaceEvents.defaultBaseName())
                } label: {
                    Label("Salgo de base", systemImage: "arrow.up.right.circle")
                }
                .buttonStyle(BaseButtonStyle(active: inBase))
            }
        }
    }

    @ViewBuilder
    private var lateReasonCards: some View {
        let pending = focusBase.filter { $0.leaving && !$0.isZone && $0.askReason && $0.note.isEmpty }
        ForEach(pending) { event in
            LateReasonCard(event: event)
        }
    }

    @ViewBuilder
    private var quickIncidents: some View {
        if isWorking && openIncidents.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Incidencia rápida")
                    .font(.headline)
                ReasonChips(options: Presets.list(.incident)) { reason in
                    context.insert(Incident(start: Date(), text: reason))
                    try? context.save()
                    ShiftSync.refresh(context)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .mjCardBackground()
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
            .mjCardBackground()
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
        let stops = focusStops.filter { $0.kind != "service" && $0.kind != "return" }
        if !stops.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                MJTitle("Paradas largas", systemImage: "pause.circle")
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
                        .contentShape(Rectangle())
                        .onTapGesture { target = .stop(stop) }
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
                                Button("Corregir") { target = .stop(stop) }
                            Button("Eliminar", role: .destructive) { context.delete(stop); try? context.save(); ShiftSync.refresh(context) }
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
            .mjCardBackground()
        }
    }

    // MARK: - Zona de trabajo y servicios

    private var hasZones: Bool { WorkPlaces.load().contains(where: \.isZone) }

    private var lastZoneEvent: BaseEvent? { recentBase.last(where: \.isZone) }
    private var isOutsideZone: Bool { lastZoneEvent?.leaving ?? false }

    private var focusServices: [Stop] { focusStops.filter { $0.kind == "service" || $0.kind == "return" } }
    private var openReturn: Stop? { recentStops.first { $0.kind == "return" && $0.end == nil } }

    @ViewBuilder
    private func zoneSummary(figures: (worked: TimeInterval, registered: TimeInterval, night: TimeInterval, isOpen: Bool), zone: ZoneTimes) -> some View {
        if zone.outside > 0 || zone.withService > 0 {
            VStack(spacing: 2) {
                Text(LF("Fuera de zona sin servicio: %@", Fmt.hm(zone.outside)))
                if zone.withService > 0 {
                    Text(LF("Fuera de zona con servicio: %@", Fmt.hm(zone.withService)))
                }
                Text(LF("Pagado sin contar fuera de zona: %@", Fmt.hm(max(0, figures.worked - zone.outside))))
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
    }

    /// Zona de trabajo y servicios activos (modo conductor, con una zona guardada o movimientos de zona).
    @ViewBuilder
    private func zoneSection(now: Date) -> some View {
        let hasMovements = focusBase.contains(where: \.isZone) || !focusServices.isEmpty
        if isVehicle && (hasZones || hasMovements) {
            VStack(alignment: .leading, spacing: 10) {
                MJTitle("Zona de trabajo", systemImage: "map")
                if isOutsideZone, let since = lastZoneEvent?.time {
                    if let coming = openReturn {
                        Label(LF("Volviendo a la zona desde las %@. Cuenta como trabajo hasta que llegues.", coming.start.formatted(date: .omitted, time: .shortened)), systemImage: "arrow.uturn.backward")
                            .font(.callout)
                            .foregroundStyle(.green)
                    } else {
                        Label(LF("Fuera de la zona desde las %@", since.formatted(date: .omitted, time: .shortened)), systemImage: "location.slash")
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }
                } else if hasZones {
                    Label("Dentro de la zona", systemImage: "location")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if isWorking {
                    HStack(spacing: 10) {
                        Button {
                            if !isOutsideZone {
                                PlaceEvents.logZone(entering: false, name: zoneName, notify: false)
                            } else if openReturn != nil {
                                PlaceEvents.logZone(entering: true, name: zoneName, notify: false)
                            } else {
                                ClockService.startReturn(context)
                            }
                        } label: {
                            Label(zoneButtonTitle, systemImage: zoneButtonSymbol)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isOutsideZone ? Color.accentColor : Color.gray)

                        Button {
                            ClockService.toggleService(context)
                        } label: {
                            Label(openServices.isEmpty ? LocalizedStringKey("Inicio servicio") : LocalizedStringKey("Fin servicio"),
                                  systemImage: openServices.isEmpty ? "car" : "car.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(openServices.isEmpty ? Color.accentColor : Color.green)
                    }
                    Text("Marca los servicios y pulsa Vuelta a zona de trabajo al volver: ese rato no cuenta como tiempo fuera de zona. Si no la pulsas, el regreso cuenta como fuera de zona.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                ForEach(focusServices) { stop in
                    Button {
                        target = .stop(stop)
                    } label: {
                        HStack {
                            Label(stop.kind == "return" ? LocalizedStringKey("Regreso a la zona") : LocalizedStringKey("Servicio activo"),
                                  systemImage: stop.kind == "return" ? "arrow.uturn.backward" : "car")
                            Spacer()
                            Text("\(stop.start.formatted(date: .omitted, time: .shortened)) – \(stop.end.map { $0.formatted(date: .omitted, time: .shortened) } ?? L("en curso"))")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .mjCardBackground()
        }
    }

    private var zoneButtonTitle: LocalizedStringKey {
        if !isOutsideZone { return LocalizedStringKey("Salgo de la zona") }
        return openReturn != nil ? LocalizedStringKey("Ya estoy en la zona") : LocalizedStringKey("Vuelta a zona de trabajo")
    }

    private var zoneButtonSymbol: String {
        if !isOutsideZone { return "location.slash" }
        return openReturn != nil ? "location" : "arrow.uturn.backward"
    }

    private var zoneName: String {
        let names = WorkPlaces.load().filter(\.isZone).map(\.name)
        return names.count == 1 ? names[0] : (lastZoneEvent?.place ?? "")
    }

    private var openServices: [Stop] { recentStops.filter { $0.kind == "service" && $0.end == nil } }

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
                MJTitle("Movimientos de base", systemImage: "building.2")
                ForEach(events) { event in
                    Button {
                        target = .base(event)
                    } label: {
                        BaseRow(event: event)
                            .font(.callout)
                            .multilineTextAlignment(.leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .mjCardBackground()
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
                    if incident.text == L("Incidencia sin detalle") {
                        Text("¿Qué ha sido?")
                            .font(.caption)
                        ReasonChips(options: Presets.list(.incident)) { reason in
                            incident.text = reason
                            try? context.save()
                            ShiftSync.refresh(context)
                        }
                    }
                    Button {
                        target = .incident(incident)
                    } label: {
                        Label("Corregir", systemImage: "pencil")
                    }
                    .buttonStyle(.bordered)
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
                .mjCardBackground(tint: .orange)
            }

            quickIncidents

            Button {
                showIncidentComposer = true
            } label: {
                ActionTile(title: "Registrar una incidencia", systemImage: "exclamationmark.bubble", tint: .orange)
            }
            .buttonStyle(.plain)

            let resolved = focusIncidents.filter { !$0.isOpen }
            if !resolved.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    MJTitle("Incidencias resueltas", systemImage: "exclamationmark.bubble")
                    ForEach(resolved) { incident in
                        Button {
                            target = .incident(incident)
                        } label: {
                            HStack {
                                IncidentRow(incident: incident)
                                    .font(.callout)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .mjCardBackground()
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
                MJTitle("Fichajes del turno", systemImage: "clock.badge.checkmark")
                ForEach(focusEntries) { entry in
                    Button {
                        target = .entry(entry)
                    } label: {
                        HStack {
                            EntryTimes(entry: entry)
                            Spacer()
                            Text(Fmt.hm(entry.duration(at: now)))
                                .foregroundStyle(.secondary)
                            Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
                        }
                        .font(.callout)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .mjCardBackground()
        }
    }

    @MainActor
    private func toggle() {
        if !isWorking {
            let defaults = UserDefaults.standard
            var minutes = defaults.object(forKey: Prefs.shiftStart) as? Int
            if (minutes ?? -1) < 0, defaults.bool(forKey: Prefs.reminderInOn) {
                minutes = defaults.object(forKey: Prefs.reminderInMinutes) as? Int
            }
            let today = Calendar.current.startOfDay(for: Date())
            let todayMark = marks.first { Calendar.current.startOfDay(for: $0.day) == today }?.kind
            if let early = EarlyStart.check(now: Date(), startMinutes: minutes, rules: rules, mark: todayMark) {
                earlyStart = early
                return
            }
        }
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
                    ReasonChips(options: Presets.list(.incident)) { text = $0 }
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

/// Aviso en la pantalla Hoy cuando saliste de base más tarde de lo previsto y falta el motivo.
@MainActor
struct LateReasonCard: View {
    let event: BaseEvent
    @Environment(\.modelContext) private var context
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(
                LF("Saliste de base a las %@, más tarde de lo previsto. ¿Por qué?", event.time.formatted(date: .omitted, time: .shortened)),
                systemImage: "clock.badge.exclamationmark"
            )
            .font(.subheadline.weight(.semibold))

            ReasonChips(options: Presets.list(.departure)) { save($0) }

            HStack {
                TextField("Otro motivo", text: $text)
                Button("Guardar") { save(text) }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Button("Omitir") {
                event.askReason = false
                try? context.save()
            }
            .font(.footnote)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .mjCardBackground(tint: .orange)
    }

    private func save(_ reason: String) {
        let value = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        event.note = value
        event.askReason = false
        try? context.save()
    }
}


extension EarlyStart: Identifiable {
    var id: String {
        switch self {
        case .beforeStart(let date): return "before-\(date.timeIntervalSinceReferenceDate)"
        case .nonWorkingDay: return "non-working"
        case .markedDay(let kind): return "marked-\(kind.rawValue)"
        }
    }
}

/// Pregunta el motivo cuando se inicia la jornada antes de la hora de inicio o en un día sin trabajo.
struct EarlyStartSheet: View {
    let early: EarlyStart
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""

    private var message: String {
        switch early {
        case .beforeStart(let date):
            return LF("Todavía no es tu hora de inicio (%@).", date.formatted(date: .omitted, time: .shortened))
        case .nonWorkingDay:
            return L("Hoy no es un día de trabajo en tu horario.")
        case .markedDay(let kind):
            return LF("Hoy está marcado como: %@.", kind.title)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(message, systemImage: "clock.badge.exclamationmark")
                    Text("¿Por qué quieres iniciar la jornada ahora? Se guardará como nota del fichaje.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Section("Motivo") {
                    ReasonChips(options: Presets.list(.earlyStart)) { reason = $0 }
                    TextField("Motivo", text: $reason, axis: .vertical)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Iniciar antes de hora")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Iniciar jornada") {
                        if let entry = ClockService.clockIn(context) {
                            entry.note = reason.trimmingCharacters(in: .whitespacesAndNewlines)
                            try? context.save()
                        }
                        dismiss()
                    }
                    .disabled(reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }
}

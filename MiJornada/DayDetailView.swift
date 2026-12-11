import SwiftUI
import SwiftData

/// Edición de un día: tipo de día (vacaciones, baja, festivo) y todos sus registros, que se pueden corregir o borrar.
struct DayDetailView: View {
    let day: Date
    /// Dentro del panel del calendario: sin botón Listo; guarda al cambiar de día.
    var embedded = false

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    private let reader = RulesReader()

    @Query private var entries: [TimeEntry]
    @Query private var marks: [DayMark]
    @Query private var incidents: [Incident]
    @Query private var nearbyStops: [Stop]
    @Query private var nearbyBase: [BaseEvent]
    @Query private var nearbyTrips: [Trip]
    @State private var tripSelection: Trip?
    @AppStorage(Prefs.workPlace) private var workPlace = "fixed"
    @State private var target: EditTarget?

    init(day: Date, embedded: Bool = false) {
        self.embedded = embedded
        let start = Calendar.current.startOfDay(for: day)
        let next = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        // Ventana ancha para descansos, paradas y movimientos de turnos de noche; luego se filtra por fichaje.
        let from = start.addingTimeInterval(-3 * 3600)
        let to = start.addingTimeInterval(40 * 3600)
        self.day = start
        _entries = Query(
            filter: #Predicate<TimeEntry> { $0.start >= start && $0.start < next },
            sort: \TimeEntry.start
        )
        _marks = Query(filter: #Predicate<DayMark> { $0.day >= start && $0.day < next })
        _incidents = Query(
            filter: #Predicate<Incident> { $0.start >= from && $0.start < to },
            sort: \Incident.start
        )
        _nearbyStops = Query(filter: #Predicate<Stop> { $0.start >= from && $0.start < to }, sort: \Stop.start)
        _nearbyTrips = Query(filter: #Predicate<Trip> { $0.start >= from && $0.start < to }, sort: \Trip.start)
        _nearbyBase = Query(filter: #Predicate<BaseEvent> { $0.time >= from && $0.time < to }, sort: \BaseEvent.time)
    }

    private var isVehicle: Bool { workPlace == "vehicle" }

    /// Ventana de tiempo del día: la de sus fichajes (con margen) o, sin fichajes, el día natural.
    private var dayWindow: DateInterval {
        let calendar = Calendar.current
        let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        guard let first = entries.map(\.start).min() else { return DateInterval(start: day, end: next) }
        let last = entries.map { $0.end ?? Date() }.max() ?? first
        return DateInterval(start: first.addingTimeInterval(-3 * 3600), end: max(last, first).addingTimeInterval(2 * 3600))
    }

    private var dayIncidents: [Incident] { incidents.filter { dayWindow.contains($0.start) } }
    private var dayStops: [Stop] { nearbyStops.filter { dayWindow.contains($0.start) } }
    private var dayBase: [BaseEvent] { nearbyBase.filter { dayWindow.contains($0.time) } }
    private var dayTrips: [Trip] { nearbyTrips.filter { dayWindow.contains($0.start) } }
    private var dayRests: [Stop] { dayStops.filter { $0.kind == "rest" } }
    private var dayOtherStops: [Stop] { dayStops.filter { $0.kind != "rest" } }

    /// Hora que se propone al añadir un registro: dentro del turno si lo hay, y si no, a mediodía.
    private var defaultNewDate: Date {
        if let first = entries.map(\.start).min() { return first.addingTimeInterval(3600) }
        return Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
    }

    private var markBinding: Binding<DayKind?> {
        Binding(
            get: { marks.first?.kind },
            set: { newValue in
                for mark in marks { context.delete(mark) }
                if let kind = newValue {
                    let last = UserDefaults.standard.object(forKey: Prefs.lastExtraAmount) as? Double ?? 100
                    context.insert(DayMark(day: day, kind: kind, amount: kind == .extra ? last : 0))
                }
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tipo de día") {
                    Picker("Tipo", selection: markBinding) {
                        Text("Día normal").tag(DayKind?.none)
                        ForEach(DayKind.allCases) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(DayKind?.some(kind))
                        }
                    }
                }

                if let mark = marks.first, mark.kind == .extra {
                    ExtraAmountSection(mark: mark)
                }

                if !entries.isEmpty {
                    daySummarySection
                }

                Section("Fichajes") {
                    if entries.isEmpty {
                        Text("Sin fichajes este día.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(entries) { entry in
                        editable(.entry(entry)) { EntryRow(entry: entry) }
                    }
                    .onDelete { offsets in
                        for index in offsets { ClockService.deleteEntry(id: entries[index].id, in: context) }
                    }
                }

                if !dayRests.isEmpty || !entries.isEmpty {
                    Section("Descansos") {
                        if dayRests.isEmpty {
                            Text("Sin descansos este día.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(dayRests) { stop in
                            editable(.stop(stop)) { StopRow(stop: stop) }
                        }
                        .onDelete { offsets in
                            for index in offsets { context.delete(dayRests[index]) }
                            save()
                        }
                    }
                }

                if isVehicle || !dayOtherStops.isEmpty {
                    Section("Paradas largas") {
                        if dayOtherStops.isEmpty {
                            Text("Sin paradas este día.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(dayOtherStops) { stop in
                            editable(.stop(stop)) { StopRow(stop: stop) }
                        }
                        .onDelete { offsets in
                            for index in offsets { context.delete(dayOtherStops[index]) }
                            save()
                        }
                    }
                }

                if !dayTrips.isEmpty {
                    Section("Viajes") {
                        ForEach(dayTrips) { trip in
                            Button { tripSelection = trip } label: {
                                TripRow(trip: trip).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if isVehicle || !dayBase.isEmpty {
                    Section("Movimientos de base") {
                        if dayBase.isEmpty {
                            Text("Sin movimientos de base este día.")
                                .foregroundStyle(.secondary)
                        }
                        ForEach(dayBase) { event in
                            editable(.base(event)) { BaseRow(event: event) }
                        }
                        .onDelete { offsets in
                            for index in offsets { context.delete(dayBase[index]) }
                            save()
                        }
                    }
                }

                Section("Incidencias") {
                    if dayIncidents.isEmpty {
                        Text("Sin incidencias este día.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(dayIncidents) { incident in
                        editable(.incident(incident)) { IncidentRow(incident: incident) }
                    }
                    .onDelete { offsets in
                        for index in offsets { context.delete(dayIncidents[index]) }
                        save()
                    }
                }

                Section {
                    AddRecordMenu(defaultDate: defaultNewDate, vehicleMode: isVehicle, target: $target)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .mjPageBackground()
            .navigationTitle(day.formatted(.dateTime.weekday(.wide).day().month(.wide)).firstLetterUppercased)
            .toolbar {
                if !embedded {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Listo") {
                            save()
                            dismiss()
                        }
                    }
                }
            }
            .onDisappear { if embedded { save() } }
            .mjSheet(item: $tripSelection) { trip in
                TripDetailView(trip: trip)
            }
            .mjSheet(item: $target) { item in
                RecordEditorSheet(target: item)
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 520)
        #endif
    }

    /// Fila que se abre en su editor al tocarla.
    private func editable<Row: View>(_ item: EditTarget, @ViewBuilder row: () -> Row) -> some View {
        Button {
            target = item
        } label: {
            HStack {
                row()
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "pencil").font(.caption).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func save() {
        try? context.save()
        ShiftSync.refresh(context)
    }

    @ViewBuilder
    private var daySummarySection: some View {
        let figures = Calc.dayFigures(day: day, entries: entries, rules: reader.rules, rests: dayRests, now: Date(), calendar: .current)
        let zone = ZoneTime.figures(
            day: day, entries: entries, rules: reader.rules, rests: dayRests,
            outside: ZoneTime.periods(dayBase, now: Date()),
            services: ZoneTime.serviceIntervals(dayStops, now: Date()),
            now: Date()
        )
        Section("Resumen del día") {
            LabeledContent("Registrado", value: Fmt.hm(figures.registered))
            LabeledContent("Pagado", value: Fmt.hm(figures.worked))
            if figures.night > 0 {
                LabeledContent("Nocturnas", value: Fmt.hm(figures.night))
            }
            if figures.registered > figures.worked {
                LabeledContent("Sin retribuir", value: Fmt.hm(figures.registered - figures.worked))
            }
            if zone.outside > 0 || zone.withService > 0 {
                LabeledContent("Fuera de zona sin servicio", value: Fmt.hm(zone.outside))
                if zone.withService > 0 {
                    LabeledContent("Fuera de zona con servicio", value: Fmt.hm(zone.withService))
                }
                LabeledContent("Pagado sin contar fuera de zona", value: Fmt.hm(max(0, figures.worked - zone.outside)))
            }
        }
    }
}


/// Importe bruto fijo de una jornada extra: importes habituales y uno libre.
struct ExtraAmountSection: View {
    @Bindable var mark: DayMark
    static let presets: [Double] = [80, 90, 100, 110]

    private func set(_ value: Double) {
        mark.amount = max(0, value)
        UserDefaults.standard.set(mark.amount, forKey: Prefs.lastExtraAmount)
    }

    var body: some View {
        Section {
            HStack(spacing: 8) {
                ForEach(Self.presets, id: \.self) { value in
                    Button {
                        set(value)
                    } label: {
                        Text(Fmt.euros(value, compact: true))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(mark.amount == value ? Color.accentColor : Color.gray)
                }
            }
            HStack {
                Text("Otro importe")
                Spacer()
                TextField("0", value: Binding(get: { mark.amount }, set: { set($0) }), format: .number.precision(.fractionLength(0...2)))
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 100)
                Text("€")
            }
        } header: {
            Text("Importe bruto de la jornada extra")
        } footer: {
            Text("Día de fiesta que te pagan a un importe fijo. No cuenta como horas esperadas ni afecta al saldo de horas.")
        }
    }
}

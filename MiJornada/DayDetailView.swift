import SwiftUI
import SwiftData

/// Edición de un día: tipo de día (vacaciones, baja, festivo) y sus fichajes.
struct DayDetailView: View {
    let day: Date

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    private let reader = RulesReader()

    @Query private var entries: [TimeEntry]
    @Query private var marks: [DayMark]
    @Query private var incidents: [Incident]

    init(day: Date) {
        let start = Calendar.current.startOfDay(for: day)
        let next = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        self.day = start
        _entries = Query(
            filter: #Predicate<TimeEntry> { $0.start >= start && $0.start < next },
            sort: \TimeEntry.start
        )
        _marks = Query(filter: #Predicate<DayMark> { $0.day >= start && $0.day < next })
        _incidents = Query(
            filter: #Predicate<Incident> { $0.start >= start && $0.start < next },
            sort: \Incident.start
        )
    }

    private var markBinding: Binding<DayKind?> {
        Binding(
            get: { marks.first?.kind },
            set: { newValue in
                for mark in marks { context.delete(mark) }
                if let kind = newValue {
                    context.insert(DayMark(day: day, kind: kind))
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

                if !entries.isEmpty {
                    daySummarySection
                }

                Section("Fichajes") {
                    if entries.isEmpty {
                        Text("Sin fichajes este día.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(entries) { entry in
                        EntryEditor(entry: entry)
                    }
                    .onDelete(perform: delete)

                    Button {
                        addEntry()
                    } label: {
                        Label("Añadir fichaje", systemImage: "plus")
                    }
                }

                Section("Incidencias") {
                    if incidents.isEmpty {
                        Text("Sin incidencias este día.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(incidents) { incident in
                        IncidentEditor(incident: incident)
                    }
                    .onDelete { offsets in
                        for index in offsets { context.delete(incidents[index]) }
                    }
                    Button {
                        let start = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day
                        context.insert(Incident(start: start, end: start.addingTimeInterval(1800), text: ""))
                    } label: {
                        Label("Añadir incidencia", systemImage: "plus")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(day.formatted(.dateTime.weekday(.wide).day().month(.wide)).firstLetterUppercased)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") {
                        try? context.save()
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 480)
        #endif
    }

    @ViewBuilder
    private var daySummarySection: some View {
        let figures = Calc.dayFigures(day: day, entries: entries, rules: reader.rules, now: Date(), calendar: .current)
        Section("Resumen del día") {
            LabeledContent("Registrado", value: Fmt.hm(figures.registered))
            LabeledContent("Pagado", value: Fmt.hm(figures.worked))
            if figures.night > 0 {
                LabeledContent("Nocturnas", value: Fmt.hm(figures.night))
            }
            if figures.registered > figures.worked {
                LabeledContent("Sin retribuir", value: Fmt.hm(figures.registered - figures.worked))
            }
        }
    }

    private func addEntry() {
        let calendar = Calendar.current
        let rules = reader.rules
        // Propone el turno habitual si lo hay (puede acabar al día siguiente).
        let startMinutes = UserDefaults.standard.object(forKey: Prefs.shiftStart) as? Int ?? 9 * 60
        let endMinutes = UserDefaults.standard.object(forKey: Prefs.shiftEnd) as? Int
        let start = calendar.date(byAdding: .minute, value: startMinutes, to: day) ?? day
        var end = start.addingTimeInterval(max(1, rules.dailyHours) * 3600)
        if let endMinutes, let candidate = calendar.date(byAdding: .minute, value: endMinutes, to: day) {
            end = candidate > start ? candidate : (calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate)
        }
        context.insert(TimeEntry(start: start, end: end))
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets { context.delete(entries[index]) }
    }
}

private struct EntryEditor: View {
    @Bindable var entry: TimeEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DatePicker("Entrada", selection: $entry.start, displayedComponents: .hourAndMinute)

            Toggle("En curso (sin salida)", isOn: Binding(
                get: { entry.end == nil },
                set: { inProgress in
                    entry.end = inProgress ? nil : entry.start.addingTimeInterval(3600)
                }
            ))

            if entry.end != nil {
                DatePicker("Salida", selection: Binding(
                    get: { entry.end ?? entry.start },
                    set: { entry.end = endDate(time: $0, after: entry.start) }
                ), displayedComponents: .hourAndMinute)

                if let end = entry.end, end > entry.start,
                   Calendar.current.startOfDay(for: end) > Calendar.current.startOfDay(for: entry.start) {
                    Text("La salida es al día siguiente.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let end = entry.end, end.timeIntervalSince(entry.start) > 24 * 3600 {
                    Text("Este tramo dura más de 24 horas. Revisa las horas.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            TextField("Nota (opcional)", text: $entry.note)
        }
        .padding(.vertical, 4)
    }
}

private struct IncidentEditor: View {
    @Bindable var incident: Incident

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("¿Qué ha pasado?", text: $incident.text, axis: .vertical)
            DatePicker("Inicio", selection: $incident.start, displayedComponents: .hourAndMinute)
            Toggle("Resuelta", isOn: Binding(
                get: { incident.end != nil },
                set: { resolved in
                    incident.end = resolved ? incident.start.addingTimeInterval(1800) : nil
                }
            ))
            if incident.end != nil {
                DatePicker("Fin", selection: Binding(
                    get: { incident.end ?? incident.start },
                    set: { incident.end = endDate(time: $0, after: incident.start) }
                ), displayedComponents: .hourAndMinute)
            }
        }
        .padding(.vertical, 4)
    }
}

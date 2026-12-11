import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import PDFKit

struct ReportView: View {
    @EnvironmentObject private var pro: ProStore
    private let reader = RulesReader()

    @Query(sort: \TimeEntry.start) private var entries: [TimeEntry]
    @Query private var marks: [DayMark]
    @Query(sort: \Incident.start) private var incidents: [Incident]
    @Query(sort: \BaseEvent.time) private var baseEvents: [BaseEvent]
    @Query(sort: \Stop.start) private var stops: [Stop]
    @Query(sort: \Trip.start) private var trips: [Trip]
    @AppStorage(Prefs.reportName) private var reportName = ""
    @AppStorage(Prefs.reportCompany) private var reportCompany = ""

    @State private var month = Calendar.current.startOfMonth(for: Date())
    @State private var showPaywall = false
    @State private var showExporter = false
    @State private var exportData = Data()
    @State private var exportType: UTType = .pdf
    @State private var exportName = "MiJornada"
    @State private var errorMessage: String?
    @State private var previewData: Data?
    @State private var showPreview = true

    private var rules: WorkRules { reader.rules }

    private var monthEnd: Date {
        Calendar.current.date(byAdding: DateComponents(month: 1, day: -1), to: month) ?? month
    }

    private var monthTitle: String {
        month.formatted(.dateTime.month(.wide).year()).firstLetterUppercased
    }

    private var monthStamp: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: month)
    }

    private var days: [DaySummary] {
        Calc.summaries(from: month, to: monthEnd, entries: entries, marks: marks, rules: rules, rests: stops)
    }

    private var monthEntries: [TimeEntry] {
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 1, to: monthEnd) ?? monthEnd
        return entries.filter { $0.start >= month && $0.start < end }
    }

    /// Tiempo fuera de zona del mes (solo turnos ya cerrados).
    private var zoneMonth: ZoneTimes {
        let now = Date()
        let outside = ZoneTime.periods(baseEvents, now: now)
        guard !outside.isEmpty else { return ZoneTimes() }
        let services = ZoneTime.serviceIntervals(stops, now: now)
        let calendar = Calendar.current
        var byDay: [Date: [TimeEntry]] = [:]
        for entry in monthEntries where entry.end != nil {
            byDay[calendar.startOfDay(for: entry.start), default: []].append(entry)
        }
        var result = ZoneTimes()
        for (day, list) in byDay {
            let figures = ZoneTime.figures(day: day, entries: list, rules: rules, rests: stops, outside: outside, services: services, now: now)
            result.outside += figures.outside
            result.withService += figures.withService
        }
        return result
    }

    var body: some View {
        let days = self.days
        let zoneMonth = self.zoneMonth
        let totals = Calc.totals(days)
        let issues = Compliance.issues(entries: entries, marks: marks, rules: rules, rests: stops, days: 400)
            .filter { $0.day >= month && $0.day <= monthEnd }
        let visibleDays = days.filter { $0.worked > 0 || $0.registered > 0 || $0.mark != nil }

        NavigationStack {
            List {
                Section {
                    MonthHeader(month: $month) { showPaywall = true }
                }

                Section {
                    HeroSummary(
                        title: "Trabajado (pagado)",
                        value: Fmt.hm(totals.worked),
                        items: [
                            (title: "Esperado", value: Fmt.hm(totals.expected)),
                            (title: "Saldo", value: Fmt.signed(totals.balance)),
                            (title: "Días trabajados", value: "\(totals.daysWorked)")
                        ]
                    )
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                Section("Resumen") {
                    LabeledContent("Trabajado (pagado)", value: Fmt.hm(totals.worked))
                    if totals.unpaid > 0 {
                        LabeledContent("Registrado", value: Fmt.hm(totals.registered))
                        LabeledContent("Sin retribuir", value: Fmt.hm(totals.unpaid))
                    }
                    if totals.night > 0 {
                        LabeledContent("Horas nocturnas", value: Fmt.hm(totals.night))
                        LabeledContent("Noches trabajadas", value: "\(totals.nightsWorked)")
                    }
                    if zoneMonth.outside > 0 {
                        LabeledContent("Fuera de zona sin servicio", value: Fmt.hm(zoneMonth.outside))
                        LabeledContent("Pagado sin contar fuera de zona", value: Fmt.hm(max(0, totals.worked - zoneMonth.outside)))
                    }
                    LabeledContent("Esperado", value: Fmt.hm(totals.expected))
                    LabeledContent("Saldo", value: Fmt.signed(totals.balance))
                    LabeledContent("Horas extra (exceso diario)", value: Fmt.hm(totals.overtime))
                    LabeledContent("Días trabajados", value: "\(totals.daysWorked)")
                    if totals.vacationDays > 0 {
                        LabeledContent("Vacaciones", value: LF("%lld días", totals.vacationDays))
                    }
                    if totals.sickDays > 0 {
                        LabeledContent("Baja", value: LF("%lld días", totals.sickDays))
                    }
                    if totals.holidayDays > 0 {
                        LabeledContent("Festivos", value: LF("%lld días", totals.holidayDays))
                    }
                    if totals.extraDays > 0 {
                        LabeledContent("Jornadas extra", value: LF("%lld días", totals.extraDays))
                        LabeledContent("Importe jornadas extra (bruto)", value: Fmt.euros(totals.extraAmount))
                    }
                }

                if !issues.isEmpty {
                    Section {
                        ForEach(issues) { issue in
                            Label(issue.message, systemImage: "exclamationmark.triangle")
                                .font(.callout)
                        }
                    } header: {
                        Text("Avisos de descanso")
                    } footer: {
                        Text("Avisos orientativos basados en el Estatuto de los Trabajadores. Tu convenio o tu contrato pueden establecer otros límites.")
                    }
                }

                Section("Detalle") {
                    if visibleDays.isEmpty {
                        Text("No hay datos este mes.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(visibleDays) { summary in
                        HStack {
                            Text(summary.day.formatted(.dateTime.weekday(.abbreviated).day()))
                                .frame(width: 70, alignment: .leading)
                            if let kind = summary.mark {
                                Label(kind == .extra && summary.extraAmount > 0 ? "\(kind.title) · \(Fmt.euros(summary.extraAmount))" : kind.title, systemImage: kind.symbol)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(Fmt.hm(summary.worked))
                                if summary.night > 0 {
                                    Image(systemName: "moon.fill").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if summary.mark == nil {
                                Text(Fmt.signed(summary.balance))
                                    .foregroundStyle(summary.balance >= 0 ? Color.green : Color.orange)
                            }
                        }
                        .font(.callout)
                    }
                }

                Section("Exportar") {
                    Button {
                        export(.pdf)
                    } label: {
                        Label("Exportar PDF", systemImage: "arrow.down.doc")
                    }
                    Button {
                        export(.commaSeparatedText)
                    } label: {
                        Label("Exportar CSV", systemImage: "tablecells")
                    }
                    if !pro.isPro {
                        Text("Exportar es una función Pro.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Text("Las cifras son estimaciones orientativas calculadas con tu jornada de Ajustes.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Informe")
            #if os(macOS)
            .inspector(isPresented: $showPreview) {
                PDFPreview(data: previewData)
                    .inspectorColumnWidth(min: 340, ideal: 460, max: 760)
            }
            .toolbar {
                ToolbarItem {
                    Button {
                        previewData = makePDF()
                        showPreview.toggle()
                    } label: {
                        Label("Vista previa", systemImage: "sidebar.trailing")
                    }
                }
            }
            .task(id: "\(monthStamp)-\(entries.count)-\(marks.count)-\(stops.count)-\(trips.count)-\(reportName)-\(reportCompany)") {
                previewData = makePDF()
            }
            #endif
            .mjSheet(isPresented: $showPaywall) {
                PaywallView()
            }
            .fileExporter(
                isPresented: $showExporter,
                document: ExportFile(data: exportData),
                contentType: exportType,
                defaultFilename: exportName
            ) { result in
                if case .failure(let error) = result {
                    errorMessage = error.localizedDescription
                }
            }
            .alert("No se pudo exportar", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("Aceptar", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    // MARK: - Exportar

    @MainActor
    private func export(_ type: UTType) {
        guard pro.isPro else {
            showPaywall = true
            return
        }
        if type == .pdf {
            guard let data = makePDF() else {
                errorMessage = L("No se pudo generar el PDF.")
                return
            }
            exportData = data
        } else {
            exportData = ExportService.csv(entries: monthEntries, incidents: monthIncidents, baseEvents: monthBase, stops: monthStops, trips: monthTrips)
        }
        exportType = type
        exportName = "MiJornada-\(monthStamp)"
        showExporter = true
    }

    @MainActor
    private func makePDF() -> Data? {
        let days = self.days
        return ExportService.pdf(
            title: LF("Registro de jornada · %@", monthTitle),
            worker: reportName.trimmingCharacters(in: .whitespacesAndNewlines),
            company: reportCompany.trimmingCharacters(in: .whitespacesAndNewlines),
            rows: pdfRows(days: days),
            totals: pdfTotals(Calc.totals(days)),
            incidents: pdfIncidents(),
            movements: pdfMovements()
        )
    }

    private var monthIncidents: [Incident] {
        let calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 1, to: monthEnd) ?? monthEnd
        return incidents.filter { $0.start >= month && $0.start < end }
    }

    private var monthBase: [BaseEvent] {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: monthEnd) ?? monthEnd
        return baseEvents.filter { $0.time >= month && $0.time < end }
    }

    private var monthTrips: [Trip] {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: monthEnd) ?? monthEnd
        return trips.filter { $0.start >= month && $0.start < end }
    }

    private var monthStops: [Stop] {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: monthEnd) ?? monthEnd
        return stops.filter { $0.start >= month && $0.start < end }
    }

    /// Descansos, paradas y movimientos de base del mes, en orden, una línea cada uno.
    private func pdfMovements() -> [String] {
        var items: [(Date, String)] = []
        for event in monthBase {
            let day = event.time.formatted(.dateTime.day().month(.abbreviated))
            let hour = event.time.formatted(date: .omitted, time: .shortened)
            var label: String
            if event.isZone {
                label = event.leaving ? LF("Salida de la zona %@", event.place) : LF("Entrada en la zona %@", event.place)
            } else {
                label = event.leaving ? L("Salida de base") : L("Vuelta a base")
            }
            if !event.note.isEmpty { label += " · " + event.note }
            items.append((event.time, "\(day) · \(hour) · \(label)"))
        }
        for stop in monthStops {
            let day = stop.start.formatted(.dateTime.day().month(.abbreviated))
            let from = stop.start.formatted(date: .omitted, time: .shortened)
            let to = stop.end.map { $0.formatted(date: .omitted, time: .shortened) } ?? "…"
            let kind: String
            switch stop.kind {
            case "rest": kind = L("Descanso")
            case "work": kind = L("Parada de trabajo")
            case "service": kind = L("Servicio activo")
            case "return": kind = L("Regreso a la zona")
            default: kind = L("Parada sin clasificar")
            }
            var text = "\(day) · \(from)–\(to) · \(kind)"
            if !stop.note.isEmpty { text += " · " + stop.note }
            items.append((stop.start, text))
        }
        return items.sorted { $0.0 < $1.0 }.map { $0.1 }
    }

    private func pdfIncidents() -> [String] {
        monthIncidents.map { incident in
            let day = incident.start.formatted(.dateTime.day().month(.abbreviated))
            let from = incident.start.formatted(date: .omitted, time: .shortened)
            let to = incident.end.map { $0.formatted(date: .omitted, time: .shortened) } ?? L("sin resolver")
            return "\(day) · \(from)–\(to) · \(incident.text)"
        }
    }

    private func pdfTotals(_ totals: PeriodTotals) -> [ReportTotal] {
        var result = [
            ReportTotal(label: L("Horas trabajadas"), value: Fmt.hm(totals.worked)),
            ReportTotal(label: L("Horas esperadas"), value: Fmt.hm(totals.expected)),
            ReportTotal(label: L("Saldo"), value: Fmt.signed(totals.balance)),
            ReportTotal(label: L("Horas extra (exceso diario)"), value: Fmt.hm(totals.overtime)),
            ReportTotal(label: L("Días trabajados"), value: "\(totals.daysWorked)")
        ]
        if totals.unpaid > 0 {
            result.append(ReportTotal(label: L("Horas registradas"), value: Fmt.hm(totals.registered)))
            result.append(ReportTotal(label: L("Sin retribuir"), value: Fmt.hm(totals.unpaid)))
        }
        if totals.night > 0 {
            result.append(ReportTotal(label: L("Horas nocturnas"), value: Fmt.hm(totals.night)))
        }
        if totals.vacationDays > 0 {
            result.append(ReportTotal(label: L("Vacaciones"), value: LF("%lld días", totals.vacationDays)))
        }
        if totals.sickDays > 0 {
            result.append(ReportTotal(label: L("Baja"), value: LF("%lld días", totals.sickDays)))
        }
        if totals.holidayDays > 0 {
            result.append(ReportTotal(label: L("Festivos"), value: LF("%lld días", totals.holidayDays)))
        }
        if totals.extraDays > 0 {
            result.append(ReportTotal(label: L("Jornadas extra"), value: LF("%lld días", totals.extraDays)))
            result.append(ReportTotal(label: L("Importe jornadas extra (bruto)"), value: Fmt.euros(totals.extraAmount)))
        }
        return result
    }

    private func pdfRows(days: [DaySummary]) -> [ReportRow] {
        let calendar = Calendar.current
        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"

        var byDay: [Date: [TimeEntry]] = [:]
        for entry in monthEntries {
            byDay[calendar.startOfDay(for: entry.start), default: []].append(entry)
        }

        return days
            .filter { $0.worked > 0 || $0.registered > 0 || $0.mark != nil }
            .map { summary in
                let dayEntries = (byDay[summary.day] ?? []).sorted { $0.start < $1.start }
                var intervals = dayEntries.prefix(3).map { entry -> String in
                    var end = entry.end.map { timeFormatter.string(from: $0) } ?? "…"
                    if let finish = entry.end, calendar.startOfDay(for: finish) > calendar.startOfDay(for: entry.start) {
                        end += " (+1)"
                    }
                    return "\(timeFormatter.string(from: entry.start))–\(end)"
                }.joined(separator: ", ")
                if dayEntries.count > 3 { intervals += " …" }
                if let kind = summary.mark { intervals = kind == .extra && summary.extraAmount > 0 ? "\(kind.title) · \(Fmt.euros(summary.extraAmount))" : kind.title }

                return ReportRow(
                    day: summary.day.formatted(.dateTime.weekday(.abbreviated).day()),
                    intervals: intervals,
                    worked: Fmt.hm(summary.worked),
                    expected: Fmt.hm(summary.expected),
                    balance: summary.mark == nil ? Fmt.signed(summary.balance) : "—"
                )
            }
    }
}

#if os(macOS)
/// Vista previa del PDF del informe.
struct PDFPreview: NSViewRepresentable {
    let data: Data?

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        view.document = data.flatMap { PDFDocument(data: $0) }
    }
}
#endif

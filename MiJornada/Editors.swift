import SwiftUI
import SwiftData

// MARK: - Qué se edita

/// Cualquier registro del día que se puede corregir, o uno nuevo que se quiere añadir.
enum EditTarget: Identifiable {
    case entry(TimeEntry)
    case incident(Incident)
    case base(BaseEvent)
    case stop(Stop)
    case newEntry(Date)
    case newIncident(Date)
    case newBase(Date, leaving: Bool)
    case newZone(Date, leaving: Bool)
    case newStop(Date, kind: String)

    var id: String {
        switch self {
        case .entry(let item): return "entry-\(item.id.uuidString)"
        case .incident(let item): return "incident-\(item.id.uuidString)"
        case .base(let item): return "base-\(item.id.uuidString)"
        case .stop(let item): return "stop-\(item.id.uuidString)"
        case .newEntry(let date): return "new-entry-\(date.timeIntervalSinceReferenceDate)"
        case .newIncident(let date): return "new-incident-\(date.timeIntervalSinceReferenceDate)"
        case .newBase(let date, let leaving): return "new-base-\(leaving)-\(date.timeIntervalSinceReferenceDate)"
        case .newZone(let date, let leaving): return "new-zone-\(leaving)-\(date.timeIntervalSinceReferenceDate)"
        case .newStop(let date, let kind): return "new-stop-\(kind)-\(date.timeIntervalSinceReferenceDate)"
        }
    }
}

/// Hoja que abre el editor que corresponde al registro.
struct RecordEditorSheet: View {
    let target: EditTarget

    var body: some View {
        switch target {
        case .entry(let item): EntryEditorView(entry: item, defaultStart: item.start)
        case .newEntry(let date): EntryEditorView(entry: nil, defaultStart: date)
        case .incident(let item): IncidentEditorView(incident: item, defaultStart: item.start)
        case .newIncident(let date): IncidentEditorView(incident: nil, defaultStart: date)
        case .base(let item): BaseEventEditorView(event: item, defaultTime: item.time, defaultLeaving: item.leaving)
        case .newBase(let date, let leaving): BaseEventEditorView(event: nil, defaultTime: date, defaultLeaving: leaving)
        case .newZone(let date, let leaving): BaseEventEditorView(event: nil, defaultTime: date, defaultLeaving: leaving, defaultIsZone: true)
        case .stop(let item): StopEditorView(stop: item, defaultStart: item.start, defaultKind: item.kind)
        case .newStop(let date, let kind): StopEditorView(stop: nil, defaultStart: date, defaultKind: kind)
        }
    }
}

// MARK: - Menú para añadir lo que se olvidó

/// Menú "Añadir registro": fichaje, descanso, incidencia y, en modo conductor, movimientos de base y paradas.
struct AddRecordMenu: View {
    /// Hora que se propone para el registro nuevo.
    let defaultDate: Date
    let vehicleMode: Bool
    @Binding var target: EditTarget?

    var body: some View {
        Menu {
            Button { target = .newEntry(defaultDate) } label: { Label("Fichaje", systemImage: "clock") }
            Button { target = .newStop(defaultDate, kind: "rest") } label: { Label("Descanso", systemImage: "cup.and.saucer") }
            Button { target = .newIncident(defaultDate) } label: { Label("Incidencia", systemImage: "exclamationmark.bubble") }
            if vehicleMode {
                Button { target = .newBase(defaultDate, leaving: false) } label: { Label("Entrada en base", systemImage: "arrow.down.left.circle") }
                Button { target = .newBase(defaultDate, leaving: true) } label: { Label("Salida de base", systemImage: "arrow.up.right.circle") }
                Button { target = .newZone(defaultDate, leaving: true) } label: { Label("Salida de la zona", systemImage: "location.slash") }
                Button { target = .newZone(defaultDate, leaving: false) } label: { Label("Vuelta a la zona", systemImage: "location") }
                Button { target = .newStop(defaultDate, kind: "service") } label: { Label("Servicio activo", systemImage: "car") }
                Button { target = .newStop(defaultDate, kind: "pending") } label: { Label("Parada", systemImage: "pause.circle") }
            }
        } label: {
            ActionTile(title: "Añadir un registro", systemImage: "plus", showsChevron: true)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
    }
}

// MARK: - Piezas comunes

/// Botones con motivos para tocar (incidencias, salida tardía...).
struct ReasonChips: View {
    let options: [String]
    let onPick: (String) -> Void

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(options, id: \.self) { option in
                Button {
                    onPick(option)
                } label: {
                    Text(option)
                        .font(.callout)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Reparte los elementos en líneas y salta de línea cuando no caben.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// Marco común de los editores: Guardar, Cancelar y Eliminar (con confirmación).
private struct EditorShell<Content: View>: View {
    let title: LocalizedStringKey
    let canSave: Bool
    let isNew: Bool
    let onSave: () -> Void
    let onDelete: (() -> Void)?
    let content: Content

    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    init(
        title: LocalizedStringKey,
        canSave: Bool,
        isNew: Bool,
        onSave: @escaping () -> Void,
        onDelete: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.canSave = canSave
        self.isNew = isNew
        self.onSave = onSave
        self.onDelete = onDelete
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            Form {
                content
                if onDelete != nil, !isNew {
                    Section {
                        Button("Eliminar", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        onSave()
                        dismiss()
                    }
                    .disabled(!canSave)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
            }
            .confirmationDialog("¿Eliminar este registro?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Eliminar", role: .destructive) {
                    onDelete?()
                    dismiss()
                }
                Button("Cancelar", role: .cancel) {}
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 440)
        #endif
    }
}

@MainActor
private func finishEditing(_ context: ModelContext) {
    try? context.save()
    if ClockService.openEntries(context).isEmpty { Reminders.cancelSmartExit() }
    ShiftSync.refresh(context)
}

private func trimmed(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
}

// MARK: - Fichaje

@MainActor
struct EntryEditorView: View {
    @Environment(\.modelContext) private var context
    let entry: TimeEntry?
    @State private var start: Date
    @State private var end: Date
    @State private var inProgress: Bool
    @State private var note: String

    init(entry: TimeEntry?, defaultStart: Date) {
        self.entry = entry
        let begin = entry?.start ?? defaultStart
        _start = State(initialValue: begin)
        _end = State(initialValue: entry?.end ?? ClockService.plannedEnd(after: begin) ?? begin.addingTimeInterval(8 * 3600))
        _inProgress = State(initialValue: entry.map { $0.end == nil } ?? false)
        _note = State(initialValue: entry?.note ?? "")
    }

    private var otherOpenEntry: Bool {
        ClockService.openEntries(context).contains { $0.id != entry?.id }
    }

    private var problem: LocalizedStringKey? {
        if inProgress { return otherOpenEntry ? LocalizedStringKey("Ya hay otro turno en curso.") : nil }
        if end <= start { return LocalizedStringKey("La salida tiene que ser posterior a la entrada.") }
        if end.timeIntervalSince(start) > 24 * 3600 { return LocalizedStringKey("Este tramo dura más de 24 horas. Revisa las horas.") }
        return nil
    }

    private var blocksSaving: Bool {
        if inProgress { return otherOpenEntry }
        return end <= start
    }

    var body: some View {
        EditorShell(
            title: entry == nil ? LocalizedStringKey("Nuevo fichaje") : LocalizedStringKey("Fichaje"),
            canSave: !blocksSaving,
            isNew: entry == nil,
            onSave: save,
            onDelete: entry == nil ? nil : { deleteEntry() }
        ) {
            Section {
                DatePicker("Entrada", selection: $start, displayedComponents: [.date, .hourAndMinute])
                Toggle("En curso (sin salida)", isOn: $inProgress)
                if !inProgress {
                    DatePicker("Salida", selection: $end, displayedComponents: [.date, .hourAndMinute])
                }
                if let problem {
                    Text(problem).font(.caption).foregroundStyle(.red)
                }
            }
            Section {
                TextField("Nota (opcional)", text: $note)
            }
        }
    }

    private func deleteEntry() {
        guard let entry else { return }
        ClockService.deleteEntry(id: entry.id, in: context)
    }

    private func save() {
        if let entry {
            entry.start = start
            entry.end = inProgress ? nil : end
            entry.note = note
        } else {
            context.insert(TimeEntry(start: start, end: inProgress ? nil : end, note: note))
        }
        finishEditing(context)
    }
}

// MARK: - Incidencia

@MainActor
struct IncidentEditorView: View {
    @Environment(\.modelContext) private var context
    let incident: Incident?
    @State private var text: String
    @State private var start: Date
    @State private var end: Date
    @State private var resolved: Bool

    init(incident: Incident?, defaultStart: Date) {
        self.incident = incident
        let begin = incident?.start ?? defaultStart
        _text = State(initialValue: incident?.text ?? "")
        _start = State(initialValue: begin)
        _end = State(initialValue: incident?.end ?? begin.addingTimeInterval(1800))
        _resolved = State(initialValue: incident.map { $0.end != nil } ?? true)
    }

    private var invalidRange: Bool { resolved && end <= start }

    var body: some View {
        EditorShell(
            title: incident == nil ? LocalizedStringKey("Nueva incidencia") : LocalizedStringKey("Incidencia"),
            canSave: !trimmed(text).isEmpty && !invalidRange,
            isNew: incident == nil,
            onSave: save,
            onDelete: incident == nil ? nil : { deleteIncident() }
        ) {
            Section("¿Qué ha pasado?") {
                ReasonChips(options: Presets.list(.incident)) { text = $0 }
                TextField("Escribe el motivo", text: $text, axis: .vertical)
                    .lineLimit(2...6)
            }
            Section {
                DatePicker("Inicio", selection: $start, displayedComponents: [.date, .hourAndMinute])
                Toggle("Resuelta", isOn: $resolved)
                if resolved {
                    DatePicker("Fin", selection: $end, displayedComponents: [.date, .hourAndMinute])
                }
                if invalidRange {
                    Text("El fin tiene que ser posterior al inicio.").font(.caption).foregroundStyle(.red)
                }
            }
        }
    }

    private func deleteIncident() {
        guard let incident else { return }
        context.delete(incident)
        finishEditing(context)
    }

    private func save() {
        let value = trimmed(text)
        if let incident {
            incident.text = value
            incident.start = start
            incident.end = resolved ? end : nil
        } else {
            context.insert(Incident(start: start, end: resolved ? end : nil, text: value))
        }
        finishEditing(context)
    }
}

// MARK: - Entrada o salida de base

@MainActor
struct BaseEventEditorView: View {
    @Environment(\.modelContext) private var context
    let event: BaseEvent?
    @State private var leaving: Bool
    @State private var time: Date
    @State private var place: String
    @State private var note: String
    @State private var isZone: Bool

    init(event: BaseEvent?, defaultTime: Date, defaultLeaving: Bool, defaultIsZone: Bool = false) {
        self.event = event
        _leaving = State(initialValue: event?.leaving ?? defaultLeaving)
        _time = State(initialValue: event?.time ?? defaultTime)
        _place = State(initialValue: event?.place ?? (defaultIsZone ? "" : PlaceEvents.defaultBaseName()))
        _note = State(initialValue: event?.note ?? "")
        _isZone = State(initialValue: event?.isZone ?? defaultIsZone)
    }

    var body: some View {
        EditorShell(
            title: event == nil ? LocalizedStringKey("Nuevo movimiento") : LocalizedStringKey("Movimiento de base"),
            canSave: true,
            isNew: event == nil,
            onSave: save,
            onDelete: event == nil ? nil : { deleteEvent() }
        ) {
            Section {
                Picker("Movimiento", selection: $leaving) {
                    Text("Salida").tag(true)
                    Text("Entrada").tag(false)
                }
                .pickerStyle(.segmented)
                DatePicker("Hora", selection: $time, displayedComponents: [.date, .hourAndMinute])
                TextField("Lugar (opcional)", text: $place)
                Toggle("Es una zona de trabajo, no una base", isOn: $isZone)
            }
            if leaving && !isZone {
                Section("Motivo (si saliste más tarde de lo previsto)") {
                    ReasonChips(options: Presets.list(.departure)) { note = $0 }
                    TextField("Escribe el motivo", text: $note, axis: .vertical)
                        .lineLimit(1...4)
                }
            } else {
                Section {
                    TextField("Nota (opcional)", text: $note)
                }
            }
        }
    }

    private func deleteEvent() {
        guard let event else { return }
        context.delete(event)
        finishEditing(context)
    }

    private func save() {
        let text = trimmed(note)
        if let event {
            event.leaving = leaving
            event.time = time
            event.place = trimmed(place)
            event.note = text
            event.isZone = isZone
            if !text.isEmpty { event.askReason = false }
        } else {
            let item = BaseEvent(time: time, leaving: leaving, note: text, place: trimmed(place), isZone: isZone)
            context.insert(item)
        }
        finishEditing(context)
    }
}

// MARK: - Descanso o parada

@MainActor
struct StopEditorView: View {
    @Environment(\.modelContext) private var context
    let stop: Stop?
    @State private var kind: String
    @State private var start: Date
    @State private var end: Date
    @State private var inProgress: Bool
    @State private var note: String
    @AppStorage(Prefs.workPlace) private var workPlace = "fixed"
    private var vehicleMode: Bool { workPlace == "vehicle" }

    init(stop: Stop?, defaultStart: Date, defaultKind: String) {
        self.stop = stop
        let begin = stop?.start ?? defaultStart
        _kind = State(initialValue: stop?.kind ?? defaultKind)
        _start = State(initialValue: begin)
        _end = State(initialValue: stop?.end ?? begin.addingTimeInterval(defaultKind == "rest" ? 20 * 60 : 12 * 60))
        _inProgress = State(initialValue: stop.map { $0.end == nil } ?? false)
        _note = State(initialValue: stop?.note ?? "")
    }

    /// Los descansos y los servicios pueden quedar "en curso" (sin fin), pero solo uno de cada.
    private var canBeOpen: Bool { kind == "rest" || kind == "service" || kind == "return" }

    private var otherOpen: Bool {
        let open: [Stop]
        switch kind {
        case "service": open = ClockService.openServices(context)
        case "return": open = ClockService.openReturns(context)
        default: open = ClockService.openStops(context)
        }
        return open.contains { $0.id != stop?.id }
    }

    private var problem: LocalizedStringKey? {
        if inProgress && canBeOpen {
            guard otherOpen else { return nil }
            switch kind {
            case "service": return LocalizedStringKey("Ya hay otro servicio en curso.")
            case "return": return LocalizedStringKey("Ya hay otro regreso en curso.")
            default: return LocalizedStringKey("Ya hay otro descanso en curso.")
            }
        }
        return end <= start ? LocalizedStringKey("El fin tiene que ser posterior al inicio.") : nil
    }

    private var blocksSaving: Bool {
        if inProgress && canBeOpen { return otherOpen }
        return end <= start
    }

    var body: some View {
        EditorShell(
            title: stop == nil ? LocalizedStringKey("Nuevo descanso o parada") : LocalizedStringKey("Descanso o parada"),
            canSave: !blocksSaving,
            isNew: stop == nil,
            onSave: save,
            onDelete: stop == nil ? nil : { deleteStop() }
        ) {
            Section {
                Picker("Tipo", selection: $kind) {
                    Text("Descanso").tag("rest")
                    Text("Trabajo").tag("work")
                    Text("Sin clasificar").tag("pending")
                    if vehicleMode || kind == "service" || kind == "return" {
                        Text("Servicio activo").tag("service")
                        Text("Regreso a la zona").tag("return")
                    }
                }
                DatePicker("Inicio", selection: $start, displayedComponents: [.date, .hourAndMinute])
                if canBeOpen {
                    Toggle("En curso (sin fin)", isOn: $inProgress)
                }
                if !(inProgress && canBeOpen) {
                    DatePicker("Fin", selection: $end, displayedComponents: [.date, .hourAndMinute])
                }
                if let problem {
                    Text(problem).font(.caption).foregroundStyle(.red)
                }
            } footer: {
                Text("Un descanso no cuenta como tiempo trabajado. Una parada de trabajo (espera, repostaje...) sí. Un servicio activo o el regreso a la zona de trabajo también cuentan, y evitan que ese rato se anote como fuera de zona.")
            }
            Section {
                TextField("Nota o motivo (opcional)", text: $note, axis: .vertical)
                    .lineLimit(1...4)
            }
        }
    }

    private func deleteStop() {
        guard let stop else { return }
        context.delete(stop)
        finishEditing(context)
    }

    private func save() {
        let open = inProgress && canBeOpen
        if let stop {
            stop.kind = kind
            stop.start = start
            stop.end = open ? nil : end
            stop.note = trimmed(note)
        } else {
            context.insert(Stop(start: start, end: open ? nil : end, kind: kind, note: trimmed(note)))
        }
        finishEditing(context)
    }
}

// MARK: - Filas para listas

struct EntryRow: View {
    let entry: TimeEntry
    var now: Date = Date()

    var body: some View {
        HStack {
            EntryTimes(entry: entry)
            Spacer()
            Text(Fmt.hm(entry.duration(at: now))).foregroundStyle(.secondary)
        }
    }
}

struct StopRow: View {
    let stop: Stop
    var now: Date = Date()

    private var kindLabel: LocalizedStringKey {
        switch stop.kind {
        case "rest": return LocalizedStringKey("Descanso")
        case "work": return LocalizedStringKey("Trabajo")
        case "service": return LocalizedStringKey("Servicio activo")
        case "return": return LocalizedStringKey("Regreso a la zona")
        default: return LocalizedStringKey("Sin clasificar")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("\(stop.start.formatted(date: .omitted, time: .shortened)) – \(stop.end.map { $0.formatted(date: .omitted, time: .shortened) } ?? L("en curso"))")
                    .monospacedDigit()
                Spacer()
                Text(Fmt.hm(stop.duration(at: now))).foregroundStyle(.secondary)
            }
            Text(kindLabel).font(.caption).foregroundStyle(.secondary)
            if !stop.note.isEmpty { Text(stop.note).font(.caption) }
        }
    }
}

struct BaseRow: View {
    let event: BaseEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Image(systemName: event.leaving ? "arrow.up.right.circle" : "arrow.down.left.circle")
                    .foregroundStyle(.secondary)
                if event.isZone {
                    Text(event.leaving ? LF("Salida de la zona %@", event.place) : LF("Entrada en la zona %@", event.place))
                } else {
                    Text(event.leaving ? LocalizedStringKey("Salida de base") : LocalizedStringKey("Vuelta a base"))
                }
                Spacer()
                Text(event.time.formatted(date: .omitted, time: .standard))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if !event.isZone && !event.place.isEmpty {
                Text(event.place).font(.caption).foregroundStyle(.secondary)
            }
            if !event.note.isEmpty { Text(event.note).font(.caption) }
        }
    }
}

struct IncidentRow: View {
    let incident: Incident

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(incident.text.isEmpty ? L("Incidencia sin detalle") : incident.text)
            Text(rangeText).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var rangeText: String {
        let from = incident.start.formatted(date: .omitted, time: .shortened)
        guard let end = incident.end else { return LF("Desde las %@", from) }
        return "\(from) – \(end.formatted(date: .omitted, time: .shortened))"
    }
}

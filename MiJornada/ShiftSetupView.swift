import SwiftUI

/// Asistente de turno: días, horario, hora de pago, descanso y noche.
/// Se muestra la primera vez y se puede reabrir desde Ajustes.
struct ShiftSetupView: View {
    var isFirstRun = false

    @Environment(\.dismiss) private var dismiss

    @State private var mask: Int
    @State private var startMinutes: Int
    @State private var endMinutes: Int
    @State private var hasPaidWindow: Bool
    @State private var paidFrom: Int
    @State private var paidTo: Int
    @State private var breakMinutes: Int
    @State private var breakCounts: Bool
    @State private var worksNights: Bool
    @State private var nightStart: Int
    @State private var nightEnd: Int
    @State private var dailyHours: Double
    @State private var temporary: Bool

    private let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]
    private let breakOptions = [0, 10, 15, 20, 30, 45, 60]

    init(isFirstRun: Bool = false) {
        self.isFirstRun = isFirstRun
        let defaults = UserDefaults.standard
        func int(_ key: String, _ fallback: Int) -> Int { defaults.object(forKey: key) as? Int ?? fallback }
        _mask = State(initialValue: int(Prefs.workingMask, WorkRules.defaultMask))
        let start = int(Prefs.shiftStart, 9 * 60)
        let end = int(Prefs.shiftEnd, 17 * 60)
        _startMinutes = State(initialValue: start)
        _endMinutes = State(initialValue: end)
        let from = int(Prefs.paidFrom, -1)
        let to = int(Prefs.paidTo, -1)
        _hasPaidWindow = State(initialValue: from >= 0 && to >= 0)
        _paidFrom = State(initialValue: from >= 0 ? from : start)
        _paidTo = State(initialValue: to >= 0 ? to : end)
        _breakMinutes = State(initialValue: int(Prefs.breakMinutes, 0))
        _breakCounts = State(initialValue: defaults.bool(forKey: Prefs.breakCounts))
        let nStart = int(Prefs.nightStart, 22 * 60)
        let nEnd = int(Prefs.nightEnd, 6 * 60)
        _nightStart = State(initialValue: nStart)
        _nightEnd = State(initialValue: nEnd)
        _worksNights = State(initialValue: defaults.object(forKey: Prefs.nightStart) != nil || end <= start)
        _dailyHours = State(initialValue: defaults.object(forKey: Prefs.dailyHours) as? Double ?? 8)
        _temporary = State(initialValue: defaults.bool(forKey: Prefs.contractTemporary))
    }

    private var crossesMidnight: Bool { endMinutes <= startMinutes }

    private var rules: WorkRules {
        WorkRules(
            dailyHours: dailyHours,
            mask: mask,
            nightStartMinutes: nightStart,
            nightEndMinutes: nightEnd,
            paidFromMinutes: hasPaidWindow ? paidFrom : -1,
            paidToMinutes: hasPaidWindow ? paidTo : -1,
            breakMinutes: breakMinutes,
            breakCountsAsWork: breakCounts
        )
    }

    /// Cifras de un turno típico con los datos introducidos.
    private var preview: (worked: TimeInterval, registered: TimeInterval, night: TimeInterval, isOpen: Bool) {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: Date())
        guard let start = calendar.date(byAdding: .minute, value: startMinutes, to: day) else { return (0, 0, 0, false) }
        var end = calendar.date(byAdding: .minute, value: endMinutes, to: day) ?? start
        if end <= start { end = calendar.date(byAdding: .day, value: 1, to: end) ?? end }
        let entry = TimeEntry(start: start, end: end)
        var effective = rules
        if !worksNights {
            // Sin trabajo nocturno, una ventana vacía evita contar horas de noche.
            effective.nightStartMinutes = 0
            effective.nightEndMinutes = 0
        }
        return Calc.dayFigures(day: day, entries: [entry], rules: effective, now: end, calendar: calendar)
    }

    var body: some View {
        NavigationStack {
            Form {
                if isFirstRun {
                    Section {
                        Text("Unas preguntas para ajustar la app a tu turno. Puedes cambiarlas cuando quieras en Ajustes.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    ForEach(weekdayOrder, id: \.self) { weekday in
                        Toggle(weekdayName(weekday), isOn: weekdayBinding(weekday))
                    }
                } header: {
                    Text("1. ¿Qué días empiezas a trabajar?")
                } footer: {
                    Text("Marca el día en que EMPIEZA tu turno. Si trabajas de domingo a las 20:00 a lunes a las 05:00, marca el domingo.")
                }

                Section {
                    DatePicker("Empiezo a las", selection: timeBinding($startMinutes), displayedComponents: .hourAndMinute)
                    DatePicker("Acabo a las", selection: timeBinding($endMinutes), displayedComponents: .hourAndMinute)
                    if crossesMidnight {
                        Label("Tu turno acaba al día siguiente.", systemImage: "moon.stars")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("2. ¿A qué hora fichas?")
                } footer: {
                    Text("Pon la hora a la que llegas y te vas realmente.")
                }

                Section {
                    Toggle("Me pagan desde otra hora", isOn: $hasPaidWindow.animation())
                    if hasPaidWindow {
                        DatePicker("Pagado desde las", selection: timeBinding($paidFrom), displayedComponents: .hourAndMinute)
                        DatePicker("Pagado hasta las", selection: timeBinding($paidTo), displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("3. ¿Te pagan todo el tiempo que fichas?")
                } footer: {
                    Text("Por ejemplo, si llegas a las 19:40 pero te pagan desde las 20:00, la app contará esos 20 minutos como registrados pero no retribuidos.")
                }

                Section {
                    Picker("Descanso al día", selection: $breakMinutes) {
                        ForEach(breakOptions, id: \.self) { minutes in
                            Text(minutes == 0 ? L("Sin descanso") : LF("%lld min", minutes)).tag(minutes)
                        }
                    }
                    if breakMinutes > 0 {
                        Toggle("El descanso cuenta como tiempo de trabajo", isOn: $breakCounts)
                    }
                } header: {
                    Text("4. ¿Tienes descanso (bocadillo)?")
                } footer: {
                    Text("Si fichas la salida y la entrada para el descanso, la app no lo descuenta dos veces.")
                }

                Section {
                    Toggle("Trabajo de noche", isOn: $worksNights.animation())
                    if worksNights {
                        DatePicker("La noche empieza a las", selection: timeBinding($nightStart), displayedComponents: .hourAndMinute)
                        DatePicker("La noche acaba a las", selection: timeBinding($nightEnd), displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("5. Horas nocturnas")
                } footer: {
                    Text("El Estatuto de los Trabajadores considera nocturno el periodo de 22:00 a 06:00. Tu convenio puede fijar otro; cámbialo si es tu caso.")
                }

                Section {
                    Stepper(value: $dailyHours, in: 1...12, step: 0.25) {
                        LabeledContent("Horas por turno", value: "\(dailyHours.formatted()) h")
                    }
                    let suggested = (preview.worked / 3600 * 4).rounded() / 4
                    if suggested > 0, abs(suggested - dailyHours) > 0.01 {
                        Button(LF("Usar %@ h (calculadas con tu horario)", suggested.formatted())) {
                            dailyHours = min(12, max(1, suggested))
                        }
                    }
                } header: {
                    Text("6. ¿Cuántas horas pagadas tiene tu turno?")
                } footer: {
                    Text("Es lo que se espera que trabajes cada día. Lo que pases de ahí cuenta como exceso.")
                }

                Section {
                    Picker("Tipo de contrato", selection: $temporary) {
                        Text("Indefinido").tag(false)
                        Text("Temporal").tag(true)
                    }
                } header: {
                    Text("7. Tu contrato")
                } footer: {
                    Text("Solo se usa para comprobar el porcentaje de desempleo en tu nómina.")
                }

                Section("Así queda tu turno") {
                    let figures = preview
                    LabeledContent("Registrado", value: Fmt.hm(figures.registered))
                    LabeledContent("Pagado", value: Fmt.hm(figures.worked))
                    if figures.registered > figures.worked {
                        LabeledContent("Sin retribuir", value: Fmt.hm(figures.registered - figures.worked))
                    }
                    if worksNights {
                        LabeledContent("Nocturnas", value: Fmt.hm(figures.night))
                    }
                    if mask != 0 {
                        Text(weekSummary)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .mjPageBackground()
            .navigationTitle(isFirstRun ? L("Configura tu turno") : L("Turno y horario"))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                }
                if !isFirstRun {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancelar") { dismiss() }
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Ahora no") {
                            UserDefaults.standard.set(true, forKey: Prefs.onboardingDone)
                            dismiss()
                        }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 640)
        #endif
    }

    /// "Empiezas: dom, lun, mar…"
    private var weekSummary: String {
        let symbols = Calendar.current.shortWeekdaySymbols
        let names = weekdayOrder.filter { mask & (1 << ($0 - 1)) != 0 }.map { symbols[$0 - 1] }
        return LF("Empiezas turno: %@", names.joined(separator: ", "))
    }

    private func weekdayName(_ weekday: Int) -> String {
        Calendar.current.weekdaySymbols[weekday - 1].firstLetterUppercased
    }

    private func weekdayBinding(_ weekday: Int) -> Binding<Bool> {
        Binding(
            get: { mask & (1 << (weekday - 1)) != 0 },
            set: { enabled in
                if enabled { mask |= (1 << (weekday - 1)) } else { mask &= ~(1 << (weekday - 1)) }
            }
        )
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(mask, forKey: Prefs.workingMask)
        defaults.set(startMinutes, forKey: Prefs.shiftStart)
        defaults.set(endMinutes, forKey: Prefs.shiftEnd)
        defaults.set(hasPaidWindow ? paidFrom : -1, forKey: Prefs.paidFrom)
        defaults.set(hasPaidWindow ? paidTo : -1, forKey: Prefs.paidTo)
        defaults.set(breakMinutes, forKey: Prefs.breakMinutes)
        defaults.set(breakCounts, forKey: Prefs.breakCounts)
        // Sin trabajo nocturno, se anula la ventana (inicio = fin = 0 → sin horas nocturnas).
        defaults.set(worksNights ? nightStart : 0, forKey: Prefs.nightStart)
        defaults.set(worksNights ? nightEnd : 0, forKey: Prefs.nightEnd)
        defaults.set(dailyHours, forKey: Prefs.dailyHours)
        defaults.set(temporary, forKey: Prefs.contractTemporary)
        defaults.set(true, forKey: Prefs.onboardingDone)
        dismiss()
    }
}

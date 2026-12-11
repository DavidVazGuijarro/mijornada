import SwiftUI
import SwiftData

// MARK: - Lista de calculadoras

struct CalculatorsView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    NavigationLink {
                        VacationView()
                    } label: {
                        ToolTile(title: "Vacaciones", subtitle: "Días que llevas, cuántos te quedan y cuántos te corresponden.", systemImage: "sun.max", tint: .orange)
                    }
                    NavigationLink {
                        SettlementView()
                    } label: {
                        ToolTile(title: "Finiquito e indemnización", subtitle: "Cuánto te corresponde al terminar el contrato.", systemImage: "eurosign.circle", tint: .green)
                    }
                    NavigationLink {
                        PayslipsView()
                    } label: {
                        ToolTile(title: "Nóminas", subtitle: "Lee tus nóminas y comprueba que las cifras cuadran.", systemImage: "doc.text.magnifyingglass", tint: .indigo)
                    }
                    Text("Son cálculos orientativos con la regla general. Tu convenio o tu contrato pueden mejorarla, así que compara siempre con tu documentación.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                }
                .buttonStyle(.plain)
                .padding()
                .macReadable(640)
            }
            .mjPageBackground()
            .navigationTitle("Calculadoras")
        }
    }
}

// MARK: - Ayudas de formato

private func formatDays(_ value: Double) -> String {
    let text = value.formatted(.number.precision(.fractionLength(0...1)))
    return LF("%@ días", text)
}

private func formatMoney(_ value: Double) -> String {
    value.formatted(.currency(code: "EUR"))
}

// MARK: - Vacaciones

struct VacationView: View {
    @AppStorage(Prefs.vacationAnnualDays) private var annualDays: Double = 22
    @AppStorage(Prefs.vacationUnit) private var unitRaw: String = VacationUnit.working.rawValue
    @AppStorage(Prefs.contractStart) private var contractStart: Double = 0

    @Query private var marks: [DayMark]

    private var startDate: Date? {
        contractStart > 0 ? Date(timeIntervalSinceReferenceDate: contractStart) : nil
    }

    private var hasStart: Binding<Bool> {
        Binding(
            get: { contractStart > 0 },
            set: { on in
                contractStart = on ? Date().timeIntervalSinceReferenceDate : 0
            }
        )
    }

    private var startBinding: Binding<Date> {
        Binding(
            get: { startDate ?? Date() },
            set: { contractStart = $0.timeIntervalSinceReferenceDate }
        )
    }

    var body: some View {
        let status = VacationCalc.status(annualDays: annualDays, contractStart: startDate, marks: marks)

        Form {
            Section("Tus vacaciones") {
                Stepper(value: $annualDays, in: 1...60, step: 1) {
                    LabeledContent("Días al año", value: "\(Int(annualDays))")
                }
                Picker("Tipo de días", selection: $unitRaw) {
                    ForEach(VacationUnit.allCases) { unit in
                        Text(unit.title).tag(unit.rawValue)
                    }
                }
                Toggle("Indicar inicio del contrato", isOn: hasStart)
                if hasStart.wrappedValue {
                    DatePicker("Inicio del contrato", selection: startBinding, displayedComponents: .date)
                }
            }

            Section("Este año") {
                LabeledContent("Te corresponden", value: formatDays(status.entitlementYear))
                LabeledContent("Generadas hasta hoy", value: formatDays(status.accruedToDate))
                LabeledContent("Disfrutadas hasta hoy", value: LF("%lld días", status.takenToDate))
                LabeledContent("Ya planificadas", value: LF("%lld días", status.plannedAfter))
                LabeledContent("Pendientes de disfrutar hoy", value: formatDays(status.pendingToDate))
                LabeledContent("Te quedan en el año", value: formatDays(status.remainingYear))
            }

            Section {
                Text("Los días disfrutados y planificados salen de los días que marques como Vacaciones en el Calendario. Si empezaste a mitad de año, se calcula la parte proporcional.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .macReadable()
        .navigationTitle("Vacaciones")
    }
}

// MARK: - Finiquito e indemnización

struct SettlementView: View {
    @EnvironmentObject private var pro: ProStore

    @AppStorage(Prefs.annualGross) private var annualGross: Double = 0
    @AppStorage(Prefs.payments) private var payments: Int = 12
    @AppStorage(Prefs.contractStart) private var contractStart: Double = 0
    @AppStorage(Prefs.vacationAnnualDays) private var vacationAnnualDays: Double = 22
    @AppStorage(Prefs.vacationUnit) private var unitRaw: String = VacationUnit.working.rawValue

    @Query private var marks: [DayMark]

    @State private var start = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    @State private var end = Date()
    @State private var kind: ExtinctionKind = .voluntary
    @State private var vacationPending: Double = 0
    @State private var showPaywall = false

    private var unit: VacationUnit { VacationUnit(rawValue: unitRaw) ?? .working }

    private var startBinding: Binding<Date> {
        Binding(
            get: { start },
            set: {
                start = $0
                contractStart = $0.timeIntervalSinceReferenceDate
            }
        )
    }

    private var kindBinding: Binding<ExtinctionKind> {
        Binding(
            get: { kind },
            set: { newValue in
                if newValue != .voluntary && !pro.isPro {
                    showPaywall = true
                } else {
                    kind = newValue
                }
            }
        )
    }

    private var result: SettlementResult? {
        Settlement.compute(SettlementInput(
            annualGross: annualGross,
            payments: payments,
            start: start,
            end: end,
            kind: pro.isPro ? kind : .voluntary,
            vacationDaysPending: vacationPending,
            vacationUnit: unit
        ))
    }

    var body: some View {
        Form {
            Section("Contrato") {
                TextField("Salario bruto anual (€)", value: $annualGross, format: .number)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                Picker("Pagas al año", selection: $payments) {
                    Text("12 (extras prorrateadas)").tag(12)
                    Text("14 (extras en junio y diciembre)").tag(14)
                }
                DatePicker("Inicio del contrato", selection: startBinding, displayedComponents: .date)
                DatePicker("Último día de trabajo", selection: $end, displayedComponents: .date)
            }

            Section("Vacaciones sin disfrutar") {
                Stepper(value: $vacationPending, in: 0...60, step: 0.5) {
                    LabeledContent("Días pendientes", value: formatDays(vacationPending))
                }
                Picker("Tipo de días", selection: $unitRaw) {
                    ForEach(VacationUnit.allCases) { item in
                        Text(item.title).tag(item.rawValue)
                    }
                }
                Button("Usar los de mi calendario") {
                    fillVacationFromCalendar()
                }
            }

            Section("Cómo termina el contrato") {
                Picker("Motivo", selection: kindBinding) {
                    ForEach(ExtinctionKind.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                if !pro.isPro {
                    Text("La indemnización es una función Pro.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            resultSection

            Section("Cómo se calcula") {
                Text("Importes brutos: no incluyen IRPF ni Seguridad Social ni mejoras del convenio.")
                Text("Días trabajados del último mes: salario ordinario ÷ 30.")
                Text("Con 14 pagas, la extra se genera por semestres naturales (enero a junio y julio a diciembre).")
                Text("Vacaciones: salario anual ÷ 260 (laborables) o ÷ 365 (naturales) por día.")
                Text("Indemnización: salario anual ÷ 365 por los días por año del motivo y los años de servicio (días trabajados ÷ 365), con el tope legal. Válido para contratos posteriores a febrero de 2012.")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .macReadable()
        .navigationTitle("Finiquito")
        .onAppear {
            if contractStart > 0 {
                start = Date(timeIntervalSinceReferenceDate: contractStart)
            }
        }
        .mjSheet(isPresented: $showPaywall) {
            PaywallView()
        }
    }

    @ViewBuilder
    private var resultSection: some View {
        Section("Resultado") {
            if let result {
                LabeledContent(LF("Salario de %lld días", result.daysWorkedInLastMonth), value: formatMoney(result.pendingSalary))
                if payments == 14 {
                    LabeledContent("Parte proporcional de paga extra", value: formatMoney(result.extraPay))
                }
                LabeledContent("Vacaciones no disfrutadas", value: formatMoney(result.vacationPay))
                LabeledContent("Finiquito", value: formatMoney(result.settlement))
                    .fontWeight(.semibold)

                if pro.isPro && kind != .voluntary {
                    LabeledContent("Años de servicio", value: result.yearsOfService.formatted(.number.precision(.fractionLength(2))))
                    LabeledContent("Indemnización", value: formatMoney(result.severance))
                    if result.severanceCapped {
                        Text("Se ha aplicado el tope legal de mensualidades.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("Total", value: formatMoney(result.total))
                        .fontWeight(.semibold)
                }
            } else {
                Text("Indica un salario anual y comprueba que el último día es posterior al inicio del contrato.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func fillVacationFromCalendar() {
        let status = VacationCalc.status(
            annualDays: vacationAnnualDays,
            contractStart: contractStart > 0 ? Date(timeIntervalSinceReferenceDate: contractStart) : nil,
            marks: marks,
            today: end
        )
        let value = max(0, status.pendingToDate)
        vacationPending = min(60, (value * 2).rounded() / 2)
    }
}

import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Lista e importación

struct PayslipsView: View {
    @EnvironmentObject private var pro: ProStore
    @Environment(\.modelContext) private var context

    @Query(sort: [SortDescriptor(\Payslip.year, order: .reverse), SortDescriptor(\Payslip.month, order: .reverse)])
    private var payslips: [Payslip]

    @State private var showPaywall = false
    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var photoItem: PhotosPickerItem?
    @State private var isReading = false
    @State private var errorMessage: String?
    @State private var review: ReviewItem?

    var body: some View {
        List {
            Section {
                Label("La lectura se hace en tu dispositivo. El archivo no se envía a ningún sitio ni se guarda: solo se conservan las cifras que confirmes.", systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Mis nóminas") {
                if payslips.isEmpty {
                    Text("Todavía no has añadido ninguna nómina.")
                        .foregroundStyle(.secondary)
                }
                ForEach(payslips) { slip in
                    NavigationLink {
                        PayslipDetailView(payslip: slip)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(slip.periodStart.formatted(.dateTime.month(.wide).year()).firstLetterUppercased)
                                .font(.headline)
                            Text(LF("Líquido %@", Fmt.euro(slip.net)))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    for index in offsets { context.delete(payslips[index]) }
                }
            }

            Section {
                Text("La comprobación es orientativa: usa los tipos oficiales de cotización del trabajador y las cifras que confirmes. No sustituye a tu gestoría ni a un asesor laboral.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .mjPageBackground()
        .navigationTitle("Nóminas")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { begin { showFileImporter = true } } label: {
                        Label("Importar PDF o imagen", systemImage: "doc")
                    }
                    Button { begin { showPhotoPicker = true } } label: {
                        Label("Elegir una foto", systemImage: "photo")
                    }
                    Button { begin { review = ReviewItem(draft: PayslipDraft(), existing: nil) } } label: {
                        Label("Introducir a mano", systemImage: "square.and.pencil")
                    }
                } label: {
                    Label("Añadir nómina", systemImage: "plus")
                }
                .disabled(isReading)
            }
        }
        .overlay {
            if isReading {
                ProgressView("Leyendo la nómina…")
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.pdf, .image],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { read(url: url) }
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) {
            guard let item = photoItem else { return }
            photoItem = nil
            readPhoto(item)
        }
        .mjSheet(item: $review) { item in
            PayslipEditView(item: item)
        }
        .mjSheet(isPresented: $showPaywall) {
            PaywallView()
        }
        .alert("No se pudo leer", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    /// El análisis de nóminas es una función Pro.
    private func begin(_ action: () -> Void) {
        guard pro.isPro else {
            showPaywall = true
            return
        }
        action()
    }

    private func read(url: URL) {
        isReading = true
        Task { @MainActor in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let text = try await PayslipTextExtractor.text(fromFile: url)
                finishReading(text: text)
            } catch {
                isReading = false
                errorMessage = error.localizedDescription
            }
        }
    }

    private func readPhoto(_ item: PhotosPickerItem) {
        isReading = true
        Task { @MainActor in
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else {
                    throw PayslipTextExtractor.ExtractError.unreadable
                }
                let text = try await PayslipTextExtractor.text(fromImageData: data)
                finishReading(text: text)
            } catch {
                isReading = false
                errorMessage = error.localizedDescription
            }
        }
    }

    @MainActor
    private func finishReading(text: String) {
        isReading = false
        let draft = PayslipParser.parse(text)
        if draft.hasCoreFigures {
            review = ReviewItem(draft: draft, existing: nil)
        } else {
            errorMessage = L("No he reconocido las cifras de la nómina. Prueba con otra foto o introduce los datos a mano.")
        }
    }
}

/// Nómina pendiente de revisar (nueva o existente).
struct ReviewItem: Identifiable {
    let id = UUID()
    var draft: PayslipDraft
    var existing: Payslip?
}

// MARK: - Revisión y edición de los datos

struct PayslipEditView: View {
    let item: ReviewItem

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PayslipDraft

    init(item: ReviewItem) {
        self.item = item
        var start = item.draft
        if start.year == 0 || start.month == 0 {
            let now = Calendar.current.dateComponents([.year, .month], from: Date())
            start.year = now.year ?? 2026
            start.month = now.month ?? 1
        }
        _draft = State(initialValue: start)
    }

    private var monthBinding: Binding<Int> {
        Binding(get: { draft.month }, set: { draft.month = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Revisa las cifras y corrige lo que no coincida con tu nómina. Un 0 significa que no se encontró.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Periodo") {
                    Picker("Mes", selection: monthBinding) {
                        ForEach(1...12, id: \.self) { month in
                            Text(Calendar.current.monthSymbols[month - 1].firstLetterUppercased).tag(month)
                        }
                    }
                    Stepper(value: $draft.year, in: 2020...2100) {
                        LabeledContent("Año", value: String(draft.year))
                    }
                }

                Section("Totales") {
                    moneyField("Total devengado", $draft.gross)
                    moneyField("Total a deducir", $draft.totalDeductions)
                    moneyField("Líquido a percibir", $draft.net)
                }

                Section("Seguridad Social") {
                    moneyField("Base de contingencias comunes", $draft.baseCC)
                    percentField("Contingencias comunes (tipo)", $draft.pctCC)
                    moneyField("Contingencias comunes (importe)", $draft.ssCC)
                    percentField("Desempleo (tipo)", $draft.pctUnemployment)
                    moneyField("Desempleo (importe)", $draft.ssUnemployment)
                    percentField("Formación profesional (tipo)", $draft.pctTraining)
                    moneyField("Formación profesional (importe)", $draft.ssTraining)
                    percentField("MEI (tipo)", $draft.pctMEI)
                    moneyField("MEI (importe)", $draft.ssMEI)
                }

                Section("IRPF") {
                    percentField("IRPF (tipo)", $draft.irpfPercent)
                    moneyField("IRPF (importe)", $draft.irpf)
                }

                Section("Pluses") {
                    quantityField("Nocturnidad (horas o noches)", $draft.nightQty)
                    moneyField("Nocturnidad (importe)", $draft.nightAmount)
                    quantityField("Horas extra (cantidad)", $draft.overtimeQty)
                    moneyField("Horas extra (importe)", $draft.overtimeAmount)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Datos de la nómina")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { save() }
                        .disabled(draft.net <= 0 && draft.gross <= 0)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 640)
        #endif
    }

    private func moneyField(_ title: LocalizedStringKey, _ value: Binding<Double>) -> some View {
        LabeledContent(title) {
            TextField("", value: value, format: .number.precision(.fractionLength(0...2)))
                .multilineTextAlignment(.trailing)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .frame(maxWidth: 120)
        }
    }

    private func percentField(_ title: LocalizedStringKey, _ value: Binding<Double>) -> some View {
        moneyField(title, value)
    }

    private func quantityField(_ title: LocalizedStringKey, _ value: Binding<Double>) -> some View {
        moneyField(title, value)
    }

    private func save() {
        if let existing = item.existing {
            existing.apply(draft)
        } else {
            context.insert(Payslip(draft: draft))
        }
        try? context.save()
        dismiss()
    }
}

// MARK: - Detalle y comprobaciones

struct PayslipDetailView: View {
    @Bindable var payslip: Payslip

    @AppStorage(Prefs.contractTemporary) private var temporary = false
    private let reader = RulesReader()

    @Query(sort: \TimeEntry.start) private var entries: [TimeEntry]
    @Query private var marks: [DayMark]
    @Query(filter: #Predicate<Stop> { $0.kind == "rest" }) private var rests: [Stop]

    @State private var review: ReviewItem?

    private var appFigures: AppMonthFigures {
        guard payslip.year > 0, payslip.month > 0 else { return AppMonthFigures() }
        let calendar = Calendar.current
        let start = payslip.periodStart
        let end = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: start) ?? start
        let days = Calc.summaries(from: start, to: end, entries: entries, marks: marks, rules: reader.rules, rests: rests)
        var figures = AppMonthFigures()
        for day in days where !day.isOpen {
            figures.workedHours += day.worked / 3600
            figures.nightHours += day.night / 3600
            figures.overtimeHours += day.overtime / 3600
            if day.night >= 3 * 3600 { figures.nightsWorked += 1 }
        }
        return figures
    }

    var body: some View {
        let slip = payslip.draft
        let findings = PayslipChecks.run(slip, temporaryContract: temporary, app: appFigures)

        List {
            Section("Resumen") {
                LabeledContent("Total devengado", value: Fmt.euro(slip.gross))
                LabeledContent("Total a deducir", value: Fmt.euro(slip.totalDeductions))
                LabeledContent("Líquido a percibir", value: Fmt.euro(slip.net))
                if slip.gross > 0, slip.totalDeductions > 0 {
                    LabeledContent("Retención total", value: Fmt.percent(slip.totalDeductions / slip.gross * 100))
                }
            }

            Section("Comprobaciones") {
                ForEach(findings) { finding in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: symbol(finding.level))
                            .foregroundStyle(color(finding.level))
                            .frame(width: 22)
                        Text(finding.message)
                            .font(.callout)
                    }
                }
            }

            Section {
                Picker("Tipo de contrato", selection: $temporary) {
                    Text("Indefinido").tag(false)
                    Text("Temporal").tag(true)
                }
            } footer: {
                Text("Cambia el porcentaje de desempleo que se espera: 1,55 o 1,60.")
            }

            Section {
                Text("Los tipos usados son los oficiales del trabajador para el año de la nómina. Si algo aparece como aviso, compáralo con tu nómina y consúltalo con tu gestoría o tu representante; la app no puede asegurar que haya un error.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(payslip.periodStart.formatted(.dateTime.month(.wide).year()).firstLetterUppercased)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Editar") {
                    review = ReviewItem(draft: payslip.draft, existing: payslip)
                }
            }
        }
        .mjSheet(item: $review) { item in
            PayslipEditView(item: item)
        }
    }

    private func symbol(_ level: PayslipFinding.Level) -> String {
        switch level {
        case .ok: return "checkmark.circle"
        case .warning: return "exclamationmark.triangle"
        case .info: return "info.circle"
        }
    }

    private func color(_ level: PayslipFinding.Level) -> Color {
        switch level {
        case .ok: return .green
        case .warning: return .orange
        case .info: return .secondary
        }
    }
}

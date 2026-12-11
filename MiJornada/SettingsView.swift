import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var pro: ProStore

    @AppStorage(Prefs.dailyHours) private var dailyHours: Double = 8
    @AppStorage(Prefs.workingMask) private var mask: Int = WorkRules.defaultMask
    @AppStorage(Prefs.reminderInOn) private var reminderInOn = false
    @AppStorage(Prefs.reminderInMinutes) private var reminderInMinutes = 9 * 60
    @AppStorage(Prefs.reminderOutOn) private var reminderOutOn = false
    @AppStorage(Prefs.reminderOutMinutes) private var reminderOutMinutes = 17 * 60

    @Environment(\.modelContext) private var context
    @State private var showBackupExporter = false
    @State private var showBackupImporter = false
    @State private var backupData = Data()
    @State private var backupMessage: String?
    @State private var showPaywall = false
    @State private var showShiftSetup = false
    @State private var showWipeChoice = false
    @State private var wipeSettings = false
    @State private var showWipeConfirm = false
    @AppStorage(Prefs.smartExit) private var smartExit = true
    @AppStorage(Prefs.reportName) private var reportName = ""
    @AppStorage(Prefs.reportCompany) private var reportCompany = ""
    #if os(iOS)
    @ObservedObject private var geofence = GeofenceManager.shared
    @AppStorage(Prefs.geofenceOn) private var geofenceOn = false
    #endif
    @AppStorage(Prefs.workPlace) private var workPlace = "fixed"
    @AppStorage(Prefs.autoStartAtBase) private var autoStartAtBase = true
    @AppStorage(Prefs.baseNotices) private var baseNotices = true
    @AppStorage(Prefs.shiftSummary) private var shiftSummary = true
    @AppStorage(Prefs.autoBackup) private var autoBackup = true
    @State private var lastBackup = AutoBackup.lastRun
    @State private var language = AppLanguage.stored

    /// Lunes a domingo (valores de `Calendar.weekday`).
    private let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]

    private var reminderKey: String {
        "\(reminderInOn)-\(reminderInMinutes)-\(reminderOutOn)-\(reminderOutMinutes)-\(mask)-\(language.rawValue)"
    }

    var body: some View {
        NavigationStack {
            Form {
                if show(.general) {
                    Section {
                        SettingsHero(dailyHours: dailyHours, days: weekdayOrder.filter { mask & (1 << ($0 - 1)) != 0 }.count, isPro: pro.isPro)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }

                if show(.general) {
                    Section {
                        NavigationLink {
                            HelpView()
                        } label: {
                            Label("Ayuda", systemImage: "questionmark.circle")
                        }
                        NavigationLink {
                            AboutView()
                        } label: {
                            Label("Acerca de Mi Jornada", systemImage: "info.circle")
                        }
                    }
                }

                Group {
                if show(.shift) {
                Section {
                    Button {
                        showShiftSetup = true
                    } label: {
                        Label("Configurar turno y horario", systemImage: "moon.stars")
                    }
                    Text("Días, horas de entrada y salida, hora de pago, descanso y horas nocturnas.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    MJTitle("Turno", systemImage: "moon.stars").textCase(nil)
                }
                }

                if show(.shift) {
                Section {
                    Stepper(value: $dailyHours, in: 1...12, step: 0.5) {
                        LabeledContent("Horas por día", value: "\(dailyHours.formatted()) h")
                    }
                    ForEach(weekdayOrder, id: \.self) { weekday in
                        Toggle(weekdayName(weekday), isOn: weekdayBinding(weekday))
                    }
                    Text("Marca los días en que EMPIEZAS a trabajar.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    MJTitle("Jornada", systemImage: "calendar.badge.clock").textCase(nil)
                }
                }

                if show(.shift) {
                Section {
                    Toggle("Avisar para fichar la entrada", isOn: $reminderInOn)
                    if reminderInOn {
                        DatePicker("Hora de entrada", selection: timeBinding($reminderInMinutes), displayedComponents: .hourAndMinute)
                    }
                    Toggle("Avisar para fichar la salida", isOn: $reminderOutOn)
                    if reminderOutOn {
                        DatePicker("Hora de salida", selection: timeBinding($reminderOutMinutes), displayedComponents: .hourAndMinute)
                    }
                    Text("Los avisos se repiten los días laborables que hayas marcado.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    MJTitle("Recordatorios", systemImage: "bell").textCase(nil)
                }
                }

                if show(.general) {
                Section {
                    Picker("Idioma de la app", selection: $language) {
                        ForEach(AppLanguage.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    }
                    Text("El cambio se aplica al volver a abrir la app.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    MJTitle("Idioma", systemImage: "globe").textCase(nil)
                }
                }

                if show(.shift) {
                Section {
                    Toggle("Avisar si sigo con la entrada abierta al acabar el turno", isOn: $smartExit)
                    Toggle("Resumen al terminar la jornada", isOn: $shiftSummary)
                } header: {
                    MJTitle("Aviso de fin de turno", systemImage: "bell.badge").textCase(nil)
                } footer: {
                    Text("Te pregunta si has acabado cuando pasa la hora de salida de tu turno. Si dices que sí, la salida se registra a esa hora.")
                }
                }

                if show(.work) {
                workTypeSection
                }

                if show(.work) {
                #if os(iOS)
                autoClockSection
                #else
                Section {
                    NavigationLink {
                        PlacesView()
                    } label: {
                        Label("Bases y zonas", systemImage: "mappin.and.ellipse")
                    }
                } header: {
                    MJTitle("Zonas de trabajo", systemImage: "map").textCase(nil)
                } footer: {
                    Text("Dibuja tu base y la zona de trabajo en un mapa. La vigilancia automática solo funciona en el iPhone.")
                }
                #endif
                }

                }

                Group {
                if show(.general) {
                Section {
                    TextField("Tu nombre", text: $reportName)
                    TextField("Empresa", text: $reportCompany)
                } header: {
                    MJTitle("Datos del informe", systemImage: "doc.text").textCase(nil)
                } footer: {
                    Text("Salen en la cabecera del PDF para que puedas firmarlo. Se guardan solo en este dispositivo.")
                }
                }

                if show(.general) {
                Section {
                    if pro.isPro {
                        Label("Pro activo", systemImage: "checkmark.seal")
                        Text("La sincronización con iCloud se activa al reiniciar la app. Necesitas iniciar sesión en iCloud en este dispositivo.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Button {
                            showPaywall = true
                        } label: {
                            Label("Desbloquear Pro", systemImage: "lock.open")
                        }
                    }
                    Button("Restaurar compras") {
                        Task { await pro.restore() }
                    }
                } header: {
                    MJTitle("Mi Jornada Pro", systemImage: "sparkles").textCase(nil)
                }
                }

                if show(.data) {
                Section {
                    Button {
                        do {
                            backupData = try Backup.export(context)
                            showBackupExporter = true
                        } catch {
                            backupMessage = error.localizedDescription
                        }
                    } label: {
                        Label("Exportar copia de seguridad", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        showBackupImporter = true
                    } label: {
                        Label("Importar copia de seguridad", systemImage: "square.and.arrow.down")
                    }
                    Toggle("Copia automática diaria", isOn: $autoBackup)
                    if autoBackup {
                        Text(lastBackup.map { LF("Última copia: %@", $0.formatted(date: .abbreviated, time: .shortened)) }
                             ?? L("Todavía no se ha hecho ninguna copia automática."))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        if AutoBackup.runIfNeeded(context, force: true) {
                            lastBackup = AutoBackup.lastRun
                            backupMessage = L("Copia hecha.")
                        } else {
                            backupMessage = L("No se pudo hacer la copia.")
                        }
                    } label: {
                        Label("Hacer una copia ahora", systemImage: "externaldrive.badge.plus")
                    }
                    if let backupMessage {
                        Text(backupMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    MJTitle("Copia de seguridad", systemImage: "externaldrive").textCase(nil)
                } footer: {
                    Text("Un archivo con tus fichajes, incidencias, paradas, nóminas, zonas y ajustes. Al importar no se borra nada: solo se añade lo que falta. Las copias automáticas están en la carpeta de Mi Jornada de la app Archivos (las últimas 14).")
                }
                }

                if show(.data) {
                Section {
                    Button("Borrar todos los datos", role: .destructive) { showWipeChoice = true }
                } header: {
                    MJTitle("Borrar datos", systemImage: "trash").textCase(nil)
                } footer: {
                    Text("Elimina fichajes, descansos, incidencias, viajes, días marcados y nóminas de este dispositivo. Con la sincronización de iCloud de Pro, también se borran en tus otros dispositivos. Haz antes una copia de seguridad si quieres conservarlos.")
                }
                }

                if show(.general) {
                Section {
                    Text("Tus datos se guardan en este dispositivo. No hay cuentas, anuncios ni analítica. Con Pro se sincronizan por tu iCloud, sin pasar por ningún servidor mío.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    MJTitle("Privacidad", systemImage: "lock.shield").textCase(nil)
                }
                }

                if show(.data) {
                #if DEBUG
                Section {
                    NavigationLink {
                        SimulationView()
                    } label: {
                        Label("Simulación (solo desarrollo)", systemImage: "wand.and.stars")
                    }
                } footer: {
                    Text("Solo aparece en compilaciones de desarrollo.")
                }
                #endif
                }

                if show(.general) {
                Section {
                    Text("Mi Jornada es un registro personal. Las cifras son estimaciones orientativas y no sustituyen el registro de la empresa ni el asesoramiento de un profesional.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    MJTitle("Aviso", systemImage: "info.circle").textCase(nil)
                }
                }

                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .mjPageBackground()
            .macReadable()
            .navigationTitle("Ajustes")
            #if os(macOS)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Sección", selection: $tab) {
                        ForEach(SettingsTab.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 340)
                }
            }
            #endif
            .confirmationDialog("¿Qué quieres borrar?", isPresented: $showWipeChoice, titleVisibility: .visible) {
                Button("Borrar los registros", role: .destructive) {
                    wipeSettings = false
                    showWipeConfirm = true
                }
                Button("Borrar registros y ajustes", role: .destructive) {
                    wipeSettings = true
                    showWipeConfirm = true
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Los ajustes son el turno, las zonas, los recordatorios y las preferencias.")
            }
            .alert("¿Seguro que quieres borrarlo todo?", isPresented: $showWipeConfirm) {
                Button("Borrar", role: .destructive) {
                    DataWipe.wipe(context, includeSettings: wipeSettings)
                    backupMessage = L("Datos borrados.")
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Esta acción no se puede deshacer.")
            }
            .mjSheet(isPresented: $showPaywall) {
                PaywallView()
            }
            .mjSheet(isPresented: $showShiftSetup) {
                ShiftSetupView()
            }
            .onChange(of: language) {
                AppLanguage.store(language)
            }
            .onChange(of: reminderKey) {
                Task {
                    await Reminders.reschedule(
                        inEnabled: reminderInOn,
                        inMinutes: reminderInMinutes,
                        outEnabled: reminderOutOn,
                        outMinutes: reminderOutMinutes,
                        mask: mask,
                        outNextDay: reminderOutMinutes <= reminderInMinutes
                    )
                }
            }
            .fileExporter(
                isPresented: $showBackupExporter,
                document: BackupDocument(data: backupData),
                contentType: .json,
                defaultFilename: "MiJornada-copia"
            ) { result in
                if case .failure(let error) = result { backupMessage = error.localizedDescription }
            }
            .fileImporter(isPresented: $showBackupImporter, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let added = try Backup.importData(Data(contentsOf: url), into: context)
                        backupMessage = LF("Copia importada: %lld registros añadidos.", added)
                    } catch {
                        backupMessage = L("No se pudo leer ese archivo.")
                    }
                case .failure(let error):
                    backupMessage = error.localizedDescription
                }
            }
            .alert("Aviso", isPresented: Binding(
                get: { pro.errorMessage != nil },
                set: { if !$0 { pro.errorMessage = nil } }
            )) {
                Button("Aceptar", role: .cancel) {}
            } message: {
                Text(pro.errorMessage ?? "")
            }
        }
    }

    private enum SettingsTab: String, CaseIterable, Identifiable {
        case general, shift, work, data
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .general: return "General"
            case .shift: return "Jornada"
            case .work: return "Trabajo"
            case .data: return "Datos"
            }
        }
    }

    @State private var tab: SettingsTab = .general

    /// En el Mac los ajustes se reparten en pestañas; en iPhone y iPad salen todos seguidos.
    private func show(_ target: SettingsTab) -> Bool {
        #if os(macOS)
        return tab == target
        #else
        return true
        #endif
    }

    private func weekdayName(_ weekday: Int) -> String {
        Calendar.current.weekdaySymbols[weekday - 1].firstLetterUppercased
    }

    private func weekdayBinding(_ weekday: Int) -> Binding<Bool> {
        Binding(
            get: { mask & (1 << (weekday - 1)) != 0 },
            set: { enabled in
                if enabled {
                    mask |= (1 << (weekday - 1))
                } else {
                    mask &= ~(1 << (weekday - 1))
                }
            }
        )
    }

    @ViewBuilder
    private var workTypeSection: some View {
        Section {
            Picker("Tipo de trabajo", selection: $workPlace) {
                Text("Centro de trabajo fijo").tag("fixed")
                Text("Conductor: base y vehículo").tag("vehicle")
            }
            #if os(iOS)
            .onChange(of: workPlace) { geofence.resumeIfNeeded() }
            #endif

            if workPlace == "vehicle" {
                Toggle("Empezar a contar sola a la hora de inicio si estoy en base", isOn: $autoStartAtBase)
                NavigationLink {
                    PresetsView()
                } label: {
                    Label("Motivos e incidencias rápidas", systemImage: "list.bullet")
                }
            }
        } header: {
            MJTitle("Tipo de trabajo", systemImage: "briefcase").textCase(nil)
        } footer: {
            if workPlace == "vehicle" {
                Text("Modo conductor: botones de entrada y salida de base, incidencias rápidas y paradas. El fin de jornada siempre lo marcas tú.")
            } else {
                Text("Entrada, descansos y salida. Los descansos fichados no cuentan como tiempo trabajado.")
            }
        }
    }

    #if os(iOS)
    @ViewBuilder
    private var autoClockSection: some View {
        Section {
            Toggle("Fichar al llegar al trabajo", isOn: Binding(
                get: { geofenceOn },
                set: { enabled in
                    if enabled && !pro.isPro {
                        showPaywall = true
                        return
                    }
                    geofenceOn = enabled
                    geofence.setEnabled(enabled)
                }
            ))

            NavigationLink {
                PlacesView()
            } label: {
                Label("Bases y zonas", systemImage: "mappin.and.ellipse")
            }

            if workPlace == "vehicle" {
                Toggle("Avisarme al llegar y salir de base", isOn: $baseNotices)
            }

            if geofenceOn && !geofence.isAlways {
                Label("Para fichar con la app cerrada, concede el permiso de ubicación Siempre en los Ajustes del sistema.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        } header: {
            MJTitle("Fichaje automático", systemImage: "location.circle").textCase(nil)
        } footer: {
            if workPlace == "vehicle" {
                Text("Anota llegadas y salidas de base y te pregunta por las paradas largas. La jornada cuenta desde la hora de inicio de tu turno aunque llegues antes. La ubicación se queda en tu dispositivo.")
            } else {
                Text("Ficha la entrada sola al llegar, a cualquier hora. Al salir de la zona no ficha: te pregunta si has acabado. La ubicación se queda en tu dispositivo.")
            }
        }
    }
    #endif
}

/// Cabecera de Ajustes: la marca, el turno de un vistazo y el estado de Pro.
private struct SettingsHero: View {
    let dailyHours: Double
    let days: Int
    let isPro: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.18)))
            VStack(alignment: .leading, spacing: 4) {
                Text("Mi Jornada")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                Text(LF("%@ h al día · %lld días a la semana", dailyHours.formatted(), days))
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.85))
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(MJ.brand))
        .shadow(color: MJ.accent.opacity(0.3), radius: 14, y: 6)
    }
}

import SwiftUI
import SwiftData

/// Órdenes entre menús, atajos de teclado y pantallas (solo se usan en el Mac, pero los nombres valen en todas partes).
extension Notification.Name {
    /// Iniciar o finalizar la jornada desde un menú: abre Hoy y pasa por la misma comprobación que el botón.
    static let mjStartShift = Notification.Name("mjStartShift")
    static let mjStartShiftDo = Notification.Name("mjStartShiftDo")
    static let mjNewRecord = Notification.Name("mjNewRecord")
    static let mjNewRecordDo = Notification.Name("mjNewRecordDo")
    /// `userInfo["delta"]`: -1 o 1 para mes (o semana) anterior o siguiente.
    static let mjMove = Notification.Name("mjMove")
    /// `object`: el `rawValue` de `AppSection`.
    static let mjSection = Notification.Name("mjSection")
}

extension View {
    /// Hojas con un tamaño decente en el Mac (en iPhone y iPad no cambia nada).
    func mjSheet<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        sheet(isPresented: isPresented) { content().mjSheetFrame() }
    }

    func mjSheet<Item: Identifiable, Content: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        sheet(item: item) { value in content(value).mjSheetFrame() }
    }

    @ViewBuilder
    func mjSheetFrame() -> some View {
        #if os(macOS)
        frame(minWidth: 520, idealWidth: 620, minHeight: 560, idealHeight: 680)
        #else
        self
        #endif
    }

    /// En el Mac, los formularios no se estiran a todo lo ancho de la ventana.
    @ViewBuilder
    func macReadable(_ width: CGFloat = 760) -> some View {
        #if os(macOS)
        frame(maxWidth: width).frame(maxWidth: .infinity)
        #else
        self
        #endif
    }
}

enum AppSection: String, CaseIterable, Identifiable {
    case today, calendar, report, calculators, settings, help

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .today: return "Hoy"
        case .calendar: return "Calendario"
        case .report: return "Informe"
        case .calculators: return "Calculadoras"
        case .settings: return "Ajustes"
        case .help: return "Ayuda"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "clock"
        case .calendar: return "calendar"
        case .report: return "doc.text"
        case .calculators: return "function"
        case .settings: return "gearshape"
        case .help: return "questionmark.circle"
        }
    }
}

#if os(macOS)
import AppKit

/// Barra lateral con las secciones y la pantalla elegida a la derecha.
struct MacRootView: View {
    @State private var section: AppSection? = .today

    var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: $section) { item in
                Label(item.title, systemImage: item.symbol)
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 150, ideal: 180, max: 240)
        } detail: {
            switch section ?? .today {
            case .today: TodayView()
            case .calendar: CalendarView()
            case .report: ReportView()
            case .calculators: CalculatorsView()
            case .settings: SettingsView()
            case .help: NavigationStack { HelpView() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mjSection)) { note in
            if let raw = note.object as? String, let target = AppSection(rawValue: raw) { section = target }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mjStartShift)) { _ in
            relay(.mjStartShiftDo)
        }
        .onReceive(NotificationCenter.default.publisher(for: .mjNewRecord)) { _ in
            relay(.mjNewRecordDo)
        }
    }

    /// Va a Hoy y, cuando la pantalla ya existe, le pasa la orden.
    private func relay(_ name: Notification.Name) {
        let wait = section == .today ? 0.05 : 0.35
        section = .today
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            NotificationCenter.default.post(name: name, object: nil)
        }
    }
}

/// Trae la ventana principal al frente; si se cerró, abre otra.
@MainActor
func showMainWindow(_ open: OpenWindowAction) {
    NSApp.activate(ignoringOtherApps: true)
    if let window = NSApp.windows.first(where: { $0.canBecomeMain }) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    } else {
        open(id: "main")
    }
}

/// Icono de la barra de menús: el contador de la jornada en curso.
struct MenuBarLabel: View {
    @Query(filter: #Predicate<TimeEntry> { $0.end == nil }, sort: \TimeEntry.start) private var open: [TimeEntry]

    var body: some View {
        if let entry = open.first {
            HStack(spacing: 4) {
                Image(systemName: "clock.fill")
                Text(entry.start, style: .timer).monospacedDigit()
            }
        } else {
            Image(systemName: "clock")
        }
    }
}

struct MenuBarContent: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<TimeEntry> { $0.end == nil }, sort: \TimeEntry.start) private var open: [TimeEntry]
    @Query(filter: #Predicate<Stop> { $0.kind == "rest" && $0.end == nil }) private var openRests: [Stop]

    var body: some View {
        if let entry = open.first {
            Text(LF("Jornada en curso desde las %@", entry.start.formatted(date: .omitted, time: .shortened)))
            Button("Finalizar jornada") { relay(.mjStartShift) }
            Button(openRests.isEmpty ? LocalizedStringKey("Empezar descanso") : LocalizedStringKey("Terminar descanso")) {
                ClockService.toggleRest(context)
            }
        } else {
            Button("Iniciar jornada") { relay(.mjStartShift) }
        }
        Divider()
        Button("Abrir Mi Jornada") { showMainWindow(openWindow) }
        Divider()
        Button("Salir de Mi Jornada") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }

    private func relay(_ name: Notification.Name) {
        showMainWindow(openWindow)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            NotificationCenter.default.post(name: name, object: nil)
        }
    }
}

/// Menú "Jornada" de la barra superior con sus atajos.
struct JornadaCommands: Commands {
    var body: some Commands {
        CommandMenu("Jornada") {
            Button("Iniciar o finalizar jornada") { post(.mjStartShift) }
                .keyboardShortcut("i", modifiers: .command)
            Button("Empezar o terminar descanso") {
                ClockService.toggleRest(AppContainer.shared.mainContext)
            }
            .keyboardShortcut("d", modifiers: .command)
            Button("Nuevo registro") { post(.mjNewRecord) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("Mes o semana anterior") { move(-1) }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Button("Mes o semana siguiente") { move(1) }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Divider()
            ForEach(Array(AppSection.allCases.enumerated()), id: \.element.id) { index, item in
                Button(item.title) {
                    NotificationCenter.default.post(name: .mjSection, object: item.rawValue)
                }
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
    }

    private func post(_ name: Notification.Name) {
        NotificationCenter.default.post(name: name, object: nil)
    }

    private func move(_ delta: Int) {
        NotificationCenter.default.post(name: .mjMove, object: nil, userInfo: ["delta": delta])
    }
}
#endif

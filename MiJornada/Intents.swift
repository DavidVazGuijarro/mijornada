import AppIntents
import SwiftData

/// Fichar desde Atajos, Siri, Spotlight o el botón de acción del iPhone, sin abrir la app.
struct ToggleClockIntent: AppIntent {
    static var title: LocalizedStringResource = "Fichar entrada o salida"
    static var description = IntentDescription("Ficha la entrada si no hay turno abierto, o la salida si lo hay.")
    static var openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let working = ClockService.toggle(AppContainer.shared.mainContext)
        let message: LocalizedStringResource = working ? "Entrada fichada" : "Salida fichada"
        return .result(dialog: IntentDialog(message))
    }
}

struct MiJornadaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleClockIntent(),
            phrases: [
                "Fichar en \(.applicationName)",
                "Clock in or out with \(.applicationName)"
            ],
            shortTitle: "Fichar",
            systemImageName: "clock"
        )
    }
}

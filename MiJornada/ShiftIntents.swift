import AppIntents
import WidgetKit

#if os(iOS)
typealias ShiftActionIntent = LiveActivityIntent   // se ejecuta dentro de la app, también desde la isla dinámica
#else
typealias ShiftActionIntent = AppIntent
#endif

/// Ejecuta una orden desde un widget o la isla dinámica. Se comparte entre la app y la extensión.
/// Guarda la orden con su hora exacta, actualiza el estado al momento y, si estamos dentro de la app,
/// la aplica a la base de datos enseguida; si no, la app la aplica la próxima vez que se abra.
enum ShiftIntentRunner {
    static func run(_ kind: ShiftCommand.Kind) async {
        let command = ShiftCommand(kind: kind)
        CommandQueue.enqueue(command)
        var snapshot = ShiftSnapshotStore.load()
        snapshot.apply(command)
        ShiftSnapshotStore.save(snapshot)
        #if os(iOS)
        LiveShift.sync(snapshot, allowStart: false)
        #endif
        WidgetCenter.shared.reloadAllTimelines()
        await CommandQueue.handler?()
    }
}

struct ToggleShiftIntent: ShiftActionIntent {
    static var title: LocalizedStringResource = "Fichar entrada o salida"
    func perform() async throws -> some IntentResult {
        await ShiftIntentRunner.run(.toggle)
        return .result()
    }
}

struct FinishShiftIntent: ShiftActionIntent {
    static var title: LocalizedStringResource = "Fin de jornada"
    func perform() async throws -> some IntentResult {
        await ShiftIntentRunner.run(.finish)
        return .result()
    }
}

struct RestIntent: ShiftActionIntent {
    static var title: LocalizedStringResource = "Empezar o terminar descanso"
    func perform() async throws -> some IntentResult {
        await ShiftIntentRunner.run(.rest)
        return .result()
    }
}

struct BaseIntent: ShiftActionIntent {
    static var title: LocalizedStringResource = "Entrar o salir de la base"
    /// Si el último movimiento fue entrar en base, ahora sales; si no, entras.
    func perform() async throws -> some IntentResult {
        let inBase = ShiftSnapshotStore.load().inBase
        await ShiftIntentRunner.run(inBase ? .baseLeave : .baseEnter)
        return .result()
    }
}

struct IncidentIntent: ShiftActionIntent {
    static var title: LocalizedStringResource = "Abrir o cerrar incidencia"
    /// Si hay una incidencia abierta la cierra; si no, abre una nueva (el texto se completa luego en la app).
    func perform() async throws -> some IntentResult {
        let open = ShiftSnapshotStore.load().onIncident
        await ShiftIntentRunner.run(open ? .incidentEnd : .incident)
        return .result()
    }
}

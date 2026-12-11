import Foundation
import UserNotifications
import SwiftData

/// Identificadores de categorías y acciones de las notificaciones.
enum NotificationKind {
    static let askOut = "ASK_OUT"      // "¿Has acabado?" (salida de la ubicación o fin del turno)
    static let askOutBase = "ASK_OUT_BASE"   // vuelta a base pasada la hora de fin
    static let askIn = "ASK_IN"              // "¿Empiezas la jornada?" a la hora de inicio del turno
    static let lateOut = "LATE_OUT"          // salida de base más tarde de lo previsto
    static let stop = "STOP"                 // parada larga detectada
    static let autoIn = "AUTO_IN"      // "Entrada fichada" (con opción de deshacer)
    static let zoneOut = "ZONE_OUT"          // salida de la zona de trabajo durante el turno

    static let actionFinished = "FINISHED"
    static let actionStillWorking = "STILL_WORKING"
    static let actionUndo = "UNDO"
    static let actionIncident = "INCIDENT"
    static let actionFinishedNow = "FINISHED_NOW"
    static let actionStart = "START"
    static let actionReason = "REASON"
    /// Motivos predefinidos de salida tardía: REASON_PRESET_0, REASON_PRESET_1...
    static let actionReasonPreset = "REASON_PRESET_"
    static let actionRest = "REST"
    static let actionWorkStop = "WORK_STOP"
    static let actionStopNote = "STOP_NOTE"
    static let actionServiceOn = "SERVICE_ON"
}

/// Atiende las notificaciones y sus botones, incluso con la app cerrada.
final class NotificationCoordinator: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationCoordinator()

    func register() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let finished = UNNotificationAction(identifier: NotificationKind.actionFinished, title: L("Sí, he acabado"), options: [])
        let still = UNNotificationAction(identifier: NotificationKind.actionStillWorking, title: L("Sigo trabajando"), options: [])
        let undo = UNNotificationAction(identifier: NotificationKind.actionUndo, title: L("Deshacer"), options: [.destructive])

        let incident = UNTextInputNotificationAction(
            identifier: NotificationKind.actionIncident,
            title: L("Registrar incidencia"),
            options: [],
            textInputButtonTitle: L("Guardar"),
            textInputPlaceholder: L("¿Qué ha pasado?")
        )

        let finishedNow = UNNotificationAction(identifier: NotificationKind.actionFinishedNow, title: L("Acabo ahora"), options: [])
        let finishedArrival = UNNotificationAction(identifier: NotificationKind.actionFinished, title: L("Acabé al llegar"), options: [])
        let start = UNNotificationAction(identifier: NotificationKind.actionStart, title: L("Fichar entrada"), options: [])
        let reason = UNTextInputNotificationAction(
            identifier: NotificationKind.actionReason,
            title: L("Indicar motivo"),
            options: [],
            textInputButtonTitle: L("Guardar"),
            textInputPlaceholder: L("Motivo")
        )

        let rest = UNNotificationAction(identifier: NotificationKind.actionRest, title: L("Fue descanso"), options: [])
        let serviceOn = UNNotificationAction(identifier: NotificationKind.actionServiceOn, title: L("Estoy en un servicio"), options: [])
        let workStop = UNNotificationAction(identifier: NotificationKind.actionWorkStop, title: L("Era trabajo"), options: [])
        let stopNote = UNTextInputNotificationAction(
            identifier: NotificationKind.actionStopNote,
            title: L("Indicar motivo"),
            options: [],
            textInputButtonTitle: L("Guardar"),
            textInputPlaceholder: L("Motivo")
        )

        // Los tres primeros motivos de tu lista salen como botones; el resto, y los propios, con "Indicar motivo".
        let reasonPresets: [UNNotificationAction] = Presets.list(.departure).prefix(3).enumerated().map { index, title in
            UNNotificationAction(identifier: "\(NotificationKind.actionReasonPreset)\(index)", title: title, options: [])
        }

        center.setNotificationCategories([
            UNNotificationCategory(identifier: NotificationKind.stop, actions: [rest, workStop, stopNote], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: NotificationKind.askOutBase, actions: [finishedNow, finishedArrival, still, incident], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: NotificationKind.askIn, actions: [start], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: NotificationKind.lateOut, actions: reasonPresets + [reason], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: NotificationKind.askOut, actions: [finished, still, incident], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: NotificationKind.autoIn, actions: [undo], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: NotificationKind.zoneOut, actions: [serviceOn], intentIdentifiers: [], options: [])
        ])
    }

    // Muestra el aviso aunque la app esté abierta.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        await MainActor.run { _ = PlaceEvents.reconcileStart(AppContainer.shared.mainContext) }
        return [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        let info = response.notification.request.content.userInfo
        let hasTime = info["time"] != nil
        let time = (info["time"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? Date()
        let typed = (response as? UNTextInputNotificationResponse)?.userText
        let stopID = (info["stopID"] as? String).flatMap { UUID(uuidString: $0) }
        let eventID = (info["eventID"] as? String).flatMap { UUID(uuidString: $0) }
        let entryID = (info["entryID"] as? String).flatMap { UUID(uuidString: $0) }

        await MainActor.run {
            let context = AppContainer.shared.mainContext
            switch action {
            case NotificationKind.actionFinished:
                // La salida se registra a la hora real del aviso, no a la de pulsar el botón.
                ClockService.clockOut(context, at: min(time, Date()))
            case NotificationKind.actionFinishedNow:
                ClockService.clockOut(context, at: Date())
            case NotificationKind.actionStart:
                ClockService.clockIn(context, at: min(time, Date()))
            case NotificationKind.actionReason:
                let text = (typed ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty, let eventID {
                    let descriptor = FetchDescriptor<BaseEvent>(predicate: #Predicate { $0.id == eventID })
                    if let event = try? context.fetch(descriptor).first {
                        event.note = text
                        event.askReason = false
                        try? context.save()
                    }
                }
            case NotificationKind.actionRest, NotificationKind.actionWorkStop, NotificationKind.actionStopNote:
                guard let stopID else { break }
                let descriptor = FetchDescriptor<Stop>(predicate: #Predicate { $0.id == stopID })
                guard let stop = try? context.fetch(descriptor).first else { break }
                if action == NotificationKind.actionRest { stop.kind = "rest" }
                if action == NotificationKind.actionWorkStop { stop.kind = "work" }
                if action == NotificationKind.actionStopNote {
                    let text = (typed ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { stop.note = text }
                }
                try? context.save()
                ShiftSync.refresh(context)
            case NotificationKind.actionServiceOn:
                // El servicio cuenta desde que saliste de la zona.
                if ClockService.openServices(context).isEmpty, !ClockService.openEntries(context).isEmpty {
                    context.insert(Stop(start: min(time, Date()), end: nil, kind: "service"))
                    try? context.save()
                    ShiftSync.refresh(context)
                }
            case NotificationKind.actionUndo:
                // Si el aviso es de un inicio automático, esa hora no se vuelve a proponer.
                if hasTime { PlaceEvents.dismissAutoStart(at: time) }
                if let entryID {
                    ClockService.deleteEntry(id: entryID, in: context)
                } else if hasTime {
                    ClockService.deleteEntry(startingNear: time, in: context)
                }
            case NotificationKind.actionIncident:
                let text = (typed ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    context.insert(Incident(start: Date(), text: text))
                    try? context.save()
                }
            default:
                // Motivo predefinido de salida tardía.
                if action.hasPrefix(NotificationKind.actionReasonPreset),
                   let index = Int(action.dropFirst(NotificationKind.actionReasonPreset.count)),
                   let eventID {
                    let presets = Presets.list(.departure)
                    let descriptor = FetchDescriptor<BaseEvent>(predicate: #Predicate { $0.id == eventID })
                    if index < presets.count, let event = try? context.fetch(descriptor).first {
                        event.note = presets[index]
                        event.askReason = false
                        try? context.save()
                    }
                }
            }
        }
    }

    /// Publica una notificación inmediata.
    static func post(id: String, title: String, body: String, category: String, userInfo: [String: Any]) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = category
        content.userInfo = userInfo
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

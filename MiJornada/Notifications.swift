import Foundation
import UserNotifications
import SwiftData

/// Identificadores de categorías y acciones de las notificaciones.
enum NotificationKind {
    static let askOut = "ASK_OUT"      // "¿Has acabado?" (salida de la ubicación o fin del turno)
    static let autoIn = "AUTO_IN"      // "Entrada fichada" (con opción de deshacer)

    static let actionFinished = "FINISHED"
    static let actionStillWorking = "STILL_WORKING"
    static let actionUndo = "UNDO"
    static let actionIncident = "INCIDENT"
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

        center.setNotificationCategories([
            UNNotificationCategory(identifier: NotificationKind.askOut, actions: [finished, still, incident], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: NotificationKind.autoIn, actions: [undo], intentIdentifiers: [], options: [])
        ])
    }

    // Muestra el aviso aunque la app esté abierta.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        let info = response.notification.request.content.userInfo
        let time = (info["time"] as? Double).map { Date(timeIntervalSince1970: $0) } ?? Date()
        let typed = (response as? UNTextInputNotificationResponse)?.userText
        let entryID = (info["entryID"] as? String).flatMap { UUID(uuidString: $0) }

        await MainActor.run {
            let context = AppContainer.shared.mainContext
            switch action {
            case NotificationKind.actionFinished:
                // La salida se registra a la hora real del aviso, no a la de pulsar el botón.
                ClockService.clockOut(context, at: min(time, Date()))
            case NotificationKind.actionUndo:
                if let entryID { ClockService.deleteEntry(id: entryID, in: context) }
            case NotificationKind.actionIncident:
                let text = (typed ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    context.insert(Incident(start: Date(), text: text))
                    try? context.save()
                }
            default:
                break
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

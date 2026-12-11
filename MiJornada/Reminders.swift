import Foundation
import UserNotifications

/// Recordatorios semanales de fichaje (entrada y salida) con notificaciones locales.
enum Reminders {
    private static let ids: [String] = (1...7).flatMap { ["entrada-\($0)", "salida-\($0)"] }

    static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = try? await center.requestAuthorization(options: [.alert, .sound])
        return granted ?? false
    }

    /// Borra los avisos anteriores y programa los nuevos.
    /// Los minutos son "minutos desde medianoche" (9:00 = 540).
    static func reschedule(
        inEnabled: Bool,
        inMinutes: Int,
        outEnabled: Bool,
        outMinutes: Int,
        mask: Int,
        outNextDay: Bool = false
    ) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard inEnabled || outEnabled else { return }
        guard await requestAuthorization() else { return }

        for weekday in 1...7 where mask & (1 << (weekday - 1)) != 0 {
            if inEnabled {
                await schedule(
                    id: "entrada-\(weekday)",
                    body: L("¿Has fichado la entrada?"),
                    weekday: weekday,
                    minutes: inMinutes,
                    center: center
                )
            }
            if outEnabled {
                // En un turno de noche la salida cae en el día siguiente al que empieza.
                let outWeekday = outNextDay ? weekday % 7 + 1 : weekday
                await schedule(
                    id: "salida-\(weekday)",
                    body: L("¿Has fichado la salida?"),
                    weekday: outWeekday,
                    minutes: outMinutes,
                    center: center
                )
            }
        }
    }

    private static func schedule(
        id: String,
        body: String,
        weekday: Int,
        minutes: Int,
        center: UNUserNotificationCenter
    ) async {
        let content = UNMutableNotificationContent()
        content.title = "Mi Jornada"
        content.body = body
        content.sound = .default

        var components = DateComponents()
        components.weekday = weekday
        components.hour = max(0, min(23, minutes / 60))
        components.minute = max(0, min(59, minutes % 60))

        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        try? await center.add(request)
    }

    // MARK: - Aviso de salida según tu turno

    private static let smartExitID = "smart-exit"

    /// Programa un aviso para cuando debería acabar el turno, por si sigues con la entrada abierta.
    /// Se cancela al fichar la salida.
    static func scheduleSmartExit(clockedInAt start: Date) async {
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: Prefs.smartExit) as? Bool ?? true
        guard enabled else { return }
        guard await requestAuthorization() else { return }

        let calendar = Calendar.current
        var fire: Date
        if let endMinutes = defaults.object(forKey: Prefs.shiftEnd) as? Int,
           let todayEnd = calendar.date(byAdding: .minute, value: endMinutes, to: calendar.startOfDay(for: start)) {
            // Siguiente vez que llega la hora de fin después de la entrada.
            fire = todayEnd > start ? todayEnd : (calendar.date(byAdding: .day, value: 1, to: todayEnd) ?? todayEnd)
        } else {
            let hours = defaults.object(forKey: Prefs.dailyHours) as? Double ?? 8
            fire = start.addingTimeInterval(max(1, hours) * 3600)
        }
        // Un margen de 10 minutos antes de preguntar.
        fire = fire.addingTimeInterval(10 * 60)

        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [smartExitID])

        let content = UNMutableNotificationContent()
        content.title = L("¿Has acabado?")
        content.body = L("Tu turno debería haber terminado y sigues con la entrada abierta.")
        content.sound = .default
        content.categoryIdentifier = NotificationKind.askOut
        // Si dices que sí, la salida se registra a la hora prevista del fin de turno.
        content.userInfo = ["time": fire.addingTimeInterval(-10 * 60).timeIntervalSince1970]

        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: smartExitID, content: content, trigger: trigger))
    }

    static func cancelSmartExit() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [smartExitID])
        center.removeDeliveredNotifications(withIdentifiers: [smartExitID])
    }
}

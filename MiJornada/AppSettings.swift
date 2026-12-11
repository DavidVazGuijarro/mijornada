import SwiftUI

/// Claves de UserDefaults / @AppStorage.
enum Prefs {
    static let lastExtraAmount = "lastExtraAmount"
    static let dailyHours = "dailyHours"
    static let workingMask = "workingMask"
    static let reminderInOn = "reminderInOn"
    static let reminderInMinutes = "reminderInMinutes"
    static let reminderOutOn = "reminderOutOn"
    static let reminderOutMinutes = "reminderOutMinutes"
    static let isProCached = "isProCached"

    // Horario y turnos (todo en minutos desde medianoche)
    static let shiftStart = "shiftStart"
    static let shiftEnd = "shiftEnd"
    /// -1 = te pagan lo mismo que registras.
    static let paidFrom = "paidFrom"
    static let paidTo = "paidTo"
    static let breakMinutes = "breakMinutes"
    static let breakCounts = "breakCounts"
    static let nightStart = "nightStart"
    static let nightEnd = "nightEnd"
    static let onboardingDone = "onboardingDone"
    static let smartExit = "smartExit"
    static let geofenceOn = "geofenceOn"
    static let geoLat = "geoLat"
    static let geoLon = "geoLon"
    static let geoRadius = "geoRadius"
    /// "fixed" = centro de trabajo fijo; "vehicle" = base de vehículo (sales y vuelves).
    static let workPlace = "workPlace"
    static let baseArrivedAt = "baseArrivedAt"
    /// En modo conductor: empezar a contar sola a la hora de inicio si ya estás en base.
    static let autoStartAtBase = "autoStartAtBase"
    /// Avisar con una notificación cada vez que se detecta una llegada o salida de base (por defecto, sí).
    static let baseNotices = "baseNotices"
    /// Notificación con el resumen al terminar la jornada (por defecto, sí).
    static let shiftSummary = "shiftSummary"
    /// Copia de seguridad diaria automática (por defecto, sí) y cuándo se hizo la última.
    static let autoBackup = "autoBackup"
    static let autoBackupLast = "autoBackupLast"
    /// Si deshaces el inicio automático, la hora que has rechazado (segundos desde 1970).
    static let autoStartDismissed = "autoStartDismissed"
    /// Listas de motivos editables (incidencias rápidas y salidas tardías de base).
    static let incidentPresets = "incidentPresets"
    static let earlyStartPresets = "earlyStartPresets"
    static let departurePresets = "departurePresets"
    /// Estado de la zona de trabajo la última vez que se comprobó: 1 = dentro, 0 = fuera (sin valor = desconocido).
    static let zoneState = "zoneState"
    /// Nombre de la última zona en la que se estuvo, para anotar la salida.
    static let zoneLastName = "zoneLastName"
    /// Seguimiento preciso de la ubicación mientras haya un turno abierto (gasta más batería).
    static let preciseZoneTracking = "preciseZoneTracking"
    /// Momento (segundos) en que se entró en el círculo de una base dibujada; 0 si no se vigila de cerca.
    static let polygonWatch = "polygonWatch"
    static let reportName = "reportName"
    static let reportCompany = "reportCompany"
    static let contractTemporary = "contractTemporary"

    // Calculadoras
    static let vacationAnnualDays = "vacationAnnualDays"
    static let vacationUnit = "vacationUnit"
    /// Inicio de contrato como `timeIntervalSinceReferenceDate`; 0 = sin indicar.
    static let contractStart = "contractStart"
    static let annualGross = "annualGross"
    static let payments = "payments"
}

/// Agrupa los ajustes de jornada para que las vistas se actualicen cuando cambian.
/// Uso: `private let reader = RulesReader()` y `reader.rules`.
struct RulesReader: DynamicProperty {
    @AppStorage(Prefs.dailyHours) private var dailyHours: Double = 8
    @AppStorage(Prefs.workingMask) private var mask: Int = WorkRules.defaultMask
    @AppStorage(Prefs.nightStart) private var nightStart: Int = 22 * 60
    @AppStorage(Prefs.nightEnd) private var nightEnd: Int = 6 * 60
    @AppStorage(Prefs.paidFrom) private var paidFrom: Int = -1
    @AppStorage(Prefs.paidTo) private var paidTo: Int = -1
    @AppStorage(Prefs.breakMinutes) private var breakMinutes: Int = 0
    @AppStorage(Prefs.breakCounts) private var breakCounts: Bool = false

    var rules: WorkRules {
        WorkRules(
            dailyHours: dailyHours,
            mask: mask,
            nightStartMinutes: nightStart,
            nightEndMinutes: nightEnd,
            paidFromMinutes: paidFrom,
            paidToMinutes: paidTo,
            breakMinutes: breakMinutes,
            breakCountsAsWork: breakCounts
        )
    }
}

/// Convierte "minutos desde medianoche" en una fecha de hoy, para usar con DatePicker.
func timeBinding(_ minutes: Binding<Int>) -> Binding<Date> {
    Binding(
        get: {
            let value = max(0, minutes.wrappedValue)
            return Calendar.current.date(bySettingHour: value / 60, minute: value % 60, second: 0, of: Date()) ?? Date()
        },
        set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
    )
}

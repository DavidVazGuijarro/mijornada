import Foundation
import SwiftData

/// Un tramo de trabajo (de entrada a salida). Las pausas largas son los huecos entre tramos.
/// Un tramo se asigna al día en que empieza (un turno de noche del domingo cuenta para el domingo).
@Model
final class TimeEntry {
    var id: UUID = UUID()
    var start: Date = Date()
    var end: Date?
    var note: String = ""

    init(start: Date, end: Date? = nil, note: String = "") {
        self.id = UUID()
        self.start = start
        self.end = end
        self.note = note
    }

    var isOpen: Bool { end == nil }

    func duration(at now: Date = Date()) -> TimeInterval {
        max(0, (end ?? now).timeIntervalSince(start))
    }
}

/// Incidencia durante la jornada: se escribe qué ha pasado y se cierra cuando queda resuelta.
@Model
final class Incident {
    var id: UUID = UUID()
    var start: Date = Date()
    var end: Date?
    var text: String = ""

    init(start: Date = Date(), end: Date? = nil, text: String = "") {
        self.id = UUID()
        self.start = start
        self.end = end
        self.text = text
    }

    var isOpen: Bool { end == nil }
}

/// Salida de la base o vuelta a ella durante un turno (modo conductor).
@Model
final class BaseEvent {
    var id: UUID = UUID()
    var time: Date = Date()
    /// `true` = sale de la base; `false` = vuelve a ella.
    var leaving: Bool = true
    /// Motivo si, por ejemplo, saliste más tarde de lo previsto.
    var note: String = ""
    /// Nombre del lugar (base o zona) donde ocurrió.
    var place: String = ""
    /// `true` si es una zona de trabajo de la empresa y no una base.
    var isZone: Bool = false
    /// `true` mientras falte indicar por qué saliste más tarde de lo previsto.
    var askReason: Bool = false

    init(time: Date = Date(), leaving: Bool = true, note: String = "", place: String = "", isZone: Bool = false) {
        self.id = UUID()
        self.time = time
        self.leaving = leaving
        self.note = note
        self.place = place
        self.isZone = isZone
    }
}

/// Parada larga durante el turno (modo conductor). Se clasifica como descanso o como trabajo.
@Model
final class Stop {
    var id: UUID = UUID()
    var start: Date = Date()
    var end: Date?
    /// "pending" (sin clasificar), "rest" (descanso) o "work" (era trabajo: espera, repostaje...).
    var kind: String = "pending"
    var note: String = ""

    init(start: Date = Date(), end: Date? = nil, kind: String = "pending", note: String = "") {
        self.id = UUID()
        self.start = start
        self.end = end
        self.kind = kind
        self.note = note
    }

    func duration(at now: Date) -> TimeInterval {
        max(0, (end ?? now).timeIntervalSince(start))
    }
}

/// Tipo de día especial (no se espera jornada).
enum DayKind: String, CaseIterable, Identifiable {
    case vacation
    case sick
    case holiday
    /// Día de fiesta trabajado que la empresa paga a un importe bruto fijo.
    case extra

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vacation: return L("Vacaciones")
        case .sick: return L("Baja")
        case .holiday: return L("Festivo")
        case .extra: return L("Jornada extra")
        }
    }

    var symbol: String {
        switch self {
        case .vacation: return "sun.max"
        case .sick: return "cross.case"
        case .holiday: return "flag"
        case .extra: return "eurosign.circle"
        }
    }
}

/// Marca de un día entero (vacaciones, baja o festivo).
@Model
final class DayMark {
    var id: UUID = UUID()
    var day: Date = Date()
    var kindRaw: String = DayKind.vacation.rawValue
    /// Importe bruto fijo en euros (solo para jornadas extra).
    var amount: Double = 0

    init(day: Date, kind: DayKind, amount: Double = 0) {
        self.amount = amount
        self.id = UUID()
        self.day = Calendar.current.startOfDay(for: day)
        self.kindRaw = kind.rawValue
    }

    var kind: DayKind {
        get { DayKind(rawValue: kindRaw) ?? .vacation }
        set { kindRaw = newValue.rawValue }
    }
}

/// Datos extraídos de una nómina (solo los números, no se guarda el archivo).
/// Un 0 significa "no detectado".
@Model
final class Payslip {
    var id: UUID = UUID()
    var year: Int = 0
    var month: Int = 0
    var gross: Double = 0
    var net: Double = 0
    var totalDeductions: Double = 0
    var irpfPercent: Double = 0
    var irpf: Double = 0
    var baseCC: Double = 0
    var ssCC: Double = 0
    var ssUnemployment: Double = 0
    var ssTraining: Double = 0
    var ssMEI: Double = 0
    var pctCC: Double = 0
    var pctUnemployment: Double = 0
    var pctTraining: Double = 0
    var pctMEI: Double = 0
    var nightQty: Double = 0
    var nightAmount: Double = 0
    var overtimeQty: Double = 0
    var overtimeAmount: Double = 0
    var createdAt: Date = Date()

    init(draft: PayslipDraft) {
        self.id = UUID()
        apply(draft)
    }

    func apply(_ draft: PayslipDraft) {
        year = draft.year
        month = draft.month
        gross = draft.gross
        net = draft.net
        totalDeductions = draft.totalDeductions
        irpfPercent = draft.irpfPercent
        irpf = draft.irpf
        baseCC = draft.baseCC
        ssCC = draft.ssCC
        ssUnemployment = draft.ssUnemployment
        ssTraining = draft.ssTraining
        ssMEI = draft.ssMEI
        pctCC = draft.pctCC
        pctUnemployment = draft.pctUnemployment
        pctTraining = draft.pctTraining
        pctMEI = draft.pctMEI
        nightQty = draft.nightQty
        nightAmount = draft.nightAmount
        overtimeQty = draft.overtimeQty
        overtimeAmount = draft.overtimeAmount
    }

    var draft: PayslipDraft {
        PayslipDraft(
            year: year, month: month, gross: gross, net: net, totalDeductions: totalDeductions,
            irpfPercent: irpfPercent, irpf: irpf, baseCC: baseCC, ssCC: ssCC,
            ssUnemployment: ssUnemployment, ssTraining: ssTraining, ssMEI: ssMEI,
            pctCC: pctCC, pctUnemployment: pctUnemployment, pctTraining: pctTraining, pctMEI: pctMEI,
            nightQty: nightQty, nightAmount: nightAmount,
            overtimeQty: overtimeQty, overtimeAmount: overtimeAmount
        )
    }

    /// Primer día del mes de la nómina.
    var periodStart: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: 1)) ?? createdAt
    }
}

/// Para usar un día como elemento de `.sheet(item:)`.
struct DaySelection: Identifiable {
    let date: Date
    var id: TimeInterval { date.timeIntervalSinceReferenceDate }
}

/// Un viaje (un servicio con recorrido): hora de inicio y fin y el recorrido grabado con la ubicación.
/// El recorrido se guarda como datos comprimidos de puntos (ver `TripPoint`).
@Model
final class Trip {
    var id: UUID = UUID()
    var start: Date = Date()
    var end: Date?
    var note: String = ""
    @Attribute(.externalStorage) var routeData: Data = Data()

    init(start: Date = Date(), end: Date? = nil, note: String = "", points: [TripPoint] = []) {
        self.id = UUID()
        self.start = start
        self.end = end
        self.note = note
        self.routeData = TripRoute.encode(points)
    }

    var isOpen: Bool { end == nil }

    var points: [TripPoint] {
        get { TripRoute.decode(routeData) }
        set { routeData = TripRoute.encode(newValue) }
    }

    func summary(now: Date = Date()) -> TripSummary {
        TripStats.summary(points: points, start: start, end: end ?? now)
    }
}

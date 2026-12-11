import Foundation

// MARK: - Tipos comunes

enum VacationUnit: String, CaseIterable, Identifiable {
    case working
    case natural

    var id: String { rawValue }

    var title: String {
        switch self {
        case .working: return L("Laborables")
        case .natural: return L("Naturales")
        }
    }

    /// Divisor del salario anual para valorar un día de vacaciones.
    var payDivisor: Double {
        switch self {
        case .working: return 260
        case .natural: return 365
        }
    }
}

/// Cómo termina el contrato. Los días por año y topes son los de la regla general del
/// Estatuto de los Trabajadores para contratos posteriores a febrero de 2012.
enum ExtinctionKind: String, CaseIterable, Identifiable {
    case voluntary
    case endOfTemporary
    case objective
    case unfair

    var id: String { rawValue }

    var title: String {
        switch self {
        case .voluntary: return L("Baja voluntaria (sin indemnización)")
        case .endOfTemporary: return L("Fin de contrato temporal (12 días/año)")
        case .objective: return L("Despido objetivo (20 días/año)")
        case .unfair: return L("Despido improcedente (33 días/año)")
        }
    }

    var daysPerYear: Double {
        switch self {
        case .voluntary: return 0
        case .endOfTemporary: return 12
        case .objective: return 20
        case .unfair: return 33
        }
    }

    /// Tope en mensualidades (nil = sin tope).
    var maxMonthlyPayments: Double? {
        switch self {
        case .objective: return 12
        case .unfair: return 24
        case .voluntary, .endOfTemporary: return nil
        }
    }
}

// MARK: - Vacaciones

struct VacationStatus {
    /// Días que te corresponden este año (menos si empezaste a mitad de año).
    var entitlementYear: Double = 0
    /// Días generados hasta hoy.
    var accruedToDate: Double = 0
    /// Días de vacaciones marcados hasta hoy (incluido hoy).
    var takenToDate: Int = 0
    /// Días de vacaciones marcados a partir de mañana, este año.
    var plannedAfter: Int = 0

    var pendingToDate: Double { accruedToDate - Double(takenToDate) }
    var remainingYear: Double { entitlementYear - Double(takenToDate + plannedAfter) }
}

enum VacationCalc {
    /// Los días se generan de forma lineal a lo largo del año natural.
    /// Los días disfrutados salen de los días marcados como "Vacaciones" en el calendario.
    static func status(
        annualDays: Double,
        contractStart: Date?,
        marks: [DayMark],
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> VacationStatus {
        let todayStart = calendar.startOfDay(for: today)
        let year = calendar.component(.year, from: todayStart)
        guard
            annualDays > 0,
            let yearStart = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
            let nextYearStart = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1))
        else { return VacationStatus() }

        let daysInYear = Double(dayCount(from: yearStart, to: nextYearStart, calendar: calendar))

        var effectiveStart = yearStart
        if let contractStart {
            effectiveStart = max(yearStart, calendar.startOfDay(for: contractStart))
        }

        let daysUntilYearEnd = max(0, dayCount(from: effectiveStart, to: nextYearStart, calendar: calendar))
        let daysUntilToday = max(0, dayCount(from: effectiveStart, to: todayStart, calendar: calendar) + 1)

        let entitlement = min(annualDays, annualDays * Double(daysUntilYearEnd) / daysInYear)
        let accrued = min(entitlement, annualDays * Double(daysUntilToday) / daysInYear)

        var taken = 0
        var planned = 0
        for mark in marks where mark.kind == .vacation {
            let day = calendar.startOfDay(for: mark.day)
            guard day >= yearStart, day < nextYearStart else { continue }
            if day <= todayStart { taken += 1 } else { planned += 1 }
        }

        return VacationStatus(
            entitlementYear: entitlement,
            accruedToDate: accrued,
            takenToDate: taken,
            plannedAfter: planned
        )
    }

    private static func dayCount(from a: Date, to b: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }
}

// MARK: - Finiquito e indemnización

struct SettlementInput {
    var annualGross: Double
    /// 12 (pagas prorrateadas) o 14 (dos extras, junio y diciembre).
    var payments: Int
    var start: Date
    var end: Date
    var kind: ExtinctionKind
    var vacationDaysPending: Double
    var vacationUnit: VacationUnit
}

struct SettlementResult {
    var daysWorkedInLastMonth: Int
    var pendingSalary: Double
    var extraPay: Double
    var vacationPay: Double
    var yearsOfService: Double
    var severance: Double
    var severanceCapped: Bool

    /// Finiquito: lo que se debe por trabajo ya hecho.
    var settlement: Double { pendingSalary + extraPay + vacationPay }
    /// Finiquito más indemnización.
    var total: Double { settlement + severance }
}

enum Settlement {
    /// Devuelve nil si los datos no son válidos (salario 0, fecha de fin anterior al inicio...).
    /// Importes brutos, sin retenciones ni mejoras del convenio.
    static func compute(_ input: SettlementInput, calendar: Calendar = .current) -> SettlementResult? {
        let start = calendar.startOfDay(for: input.start)
        let end = calendar.startOfDay(for: input.end)
        guard input.annualGross > 0, input.payments > 0, end >= start else { return nil }

        let annual = input.annualGross

        // 1) Salario de los días trabajados del último mes (mes comercial de 30 días).
        let sameMonthAsStart = calendar.isDate(start, equalTo: end, toGranularity: .month)
        let dayOfMonthEnd = calendar.component(.day, from: end)
        let dayOfMonthStart = calendar.component(.day, from: start)
        let workedInMonth = sameMonthAsStart ? (dayOfMonthEnd - dayOfMonthStart + 1) : dayOfMonthEnd
        let paidDays = max(0, min(30, workedInMonth))
        let ordinaryMonthly = annual / Double(input.payments)
        let pendingSalary = ordinaryMonthly / 30 * Double(paidDays)

        // 2) Parte proporcional de la paga extra del semestre en curso (solo con 14 pagas).
        var extraPay = 0.0
        if input.payments == 14 {
            let year = calendar.component(.year, from: end)
            let firstHalf = calendar.component(.month, from: end) <= 6
            if
                let semesterStart = calendar.date(from: DateComponents(year: year, month: firstHalf ? 1 : 7, day: 1)),
                let semesterNext = calendar.date(from: DateComponents(year: firstHalf ? year : year + 1, month: firstHalf ? 7 : 1, day: 1))
            {
                let semesterDays = Double(dayCount(from: semesterStart, to: semesterNext, calendar: calendar))
                let accrualStart = max(semesterStart, start)
                let workedDays = Double(max(0, dayCount(from: accrualStart, to: end, calendar: calendar) + 1))
                extraPay = (annual / 14) * workedDays / semesterDays
            }
        }

        // 3) Vacaciones no disfrutadas.
        let vacationPay = max(0, input.vacationDaysPending) * annual / input.vacationUnit.payDivisor

        // 4) Indemnización.
        let serviceDays = Double(dayCount(from: start, to: end, calendar: calendar) + 1)
        let years = serviceDays / 365
        var severance = 0.0
        var capped = false
        if input.kind.daysPerYear > 0 {
            let raw = (annual / 365) * input.kind.daysPerYear * years
            if let months = input.kind.maxMonthlyPayments {
                let cap = annual / 12 * months
                if raw > cap {
                    severance = cap
                    capped = true
                } else {
                    severance = raw
                }
            } else {
                severance = raw
            }
        }

        return SettlementResult(
            daysWorkedInLastMonth: paidDays,
            pendingSalary: pendingSalary,
            extraPay: extraPay,
            vacationPay: vacationPay,
            yearsOfService: years,
            severance: severance,
            severanceCapped: capped
        )
    }

    private static func dayCount(from a: Date, to b: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }
}

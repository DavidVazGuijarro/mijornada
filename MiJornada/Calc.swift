import Foundation

// MARK: - Extensiones de ayuda

extension Calendar {
    func startOfMonth(for date: Date) -> Date {
        dateInterval(of: .month, for: date)?.start ?? startOfDay(for: date)
    }
}

extension String {
    var firstLetterUppercased: String {
        String(prefix(1)).uppercased() + String(dropFirst())
    }
}

// MARK: - Reglas de jornada

/// Jornada contratada: horas por día, días laborables y cómo se paga el turno.
/// `mask` usa un bit por día de la semana: bit 0 = domingo ... bit 6 = sábado
/// (mismo orden que `Calendar.component(.weekday)`, que va de 1 a 7).
/// Para turnos de noche, el día laborable es el día en que EMPIEZA el turno.
/// Los horarios se guardan en minutos desde medianoche; -1 = sin indicar.
struct WorkRules: Equatable {
    static let defaultMask = 0b0111110 // lunes a viernes

    var dailyHours: Double
    var mask: Int
    var nightStartMinutes: Int
    var nightEndMinutes: Int
    var paidFromMinutes: Int
    var paidToMinutes: Int
    var breakMinutes: Int
    var breakCountsAsWork: Bool

    init(
        dailyHours: Double = 8,
        mask: Int = WorkRules.defaultMask,
        nightStartMinutes: Int = 22 * 60,
        nightEndMinutes: Int = 6 * 60,
        paidFromMinutes: Int = -1,
        paidToMinutes: Int = -1,
        breakMinutes: Int = 0,
        breakCountsAsWork: Bool = false
    ) {
        self.dailyHours = dailyHours
        self.mask = mask
        self.nightStartMinutes = nightStartMinutes
        self.nightEndMinutes = nightEndMinutes
        self.paidFromMinutes = paidFromMinutes
        self.paidToMinutes = paidToMinutes
        self.breakMinutes = breakMinutes
        self.breakCountsAsWork = breakCountsAsWork
    }

    var hasPaidWindow: Bool { paidFromMinutes >= 0 && paidToMinutes >= 0 && paidFromMinutes != paidToMinutes }

    func isWorkingWeekday(_ weekday: Int) -> Bool {
        guard (1...7).contains(weekday) else { return false }
        return mask & (1 << (weekday - 1)) != 0
    }

    /// Segundos que se esperan trabajar ese día. Un día marcado (vacaciones,
    /// baja, festivo) o no laborable no espera nada.
    func expected(on day: Date, mark: DayKind?, calendar: Calendar = .current) -> TimeInterval {
        guard mark == nil else { return 0 }
        let weekday = calendar.component(.weekday, from: day)
        return isWorkingWeekday(weekday) ? max(0, dailyHours) * 3600 : 0
    }

    /// Ventana horaria (puede cruzar la medianoche) que empieza el día `day`.
    private func window(from startMinutes: Int, to endMinutes: Int, startingOn day: Date, calendar: Calendar) -> DateInterval? {
        let midnight = calendar.startOfDay(for: day)
        guard let begin = calendar.date(byAdding: .minute, value: startMinutes, to: midnight) else { return nil }
        let length = endMinutes > startMinutes ? endMinutes - startMinutes : endMinutes + 24 * 60 - startMinutes
        guard length > 0, let finish = calendar.date(byAdding: .minute, value: length, to: begin) else { return nil }
        return DateInterval(start: begin, end: finish)
    }

    /// Ventana de tiempo pagado que empieza ese día (nil si se paga todo lo registrado).
    func paidWindow(startingOn day: Date, calendar: Calendar = .current) -> DateInterval? {
        guard hasPaidWindow else { return nil }
        return window(from: paidFromMinutes, to: paidToMinutes, startingOn: day, calendar: calendar)
    }

    /// Ventana nocturna que empieza ese día (por defecto 22:00 a 06:00 del siguiente).
    func nightWindow(startingOn day: Date, calendar: Calendar = .current) -> DateInterval? {
        // Inicio = fin significa "sin horario nocturno".
        guard nightStartMinutes != nightEndMinutes else { return nil }
        return window(from: nightStartMinutes, to: nightEndMinutes, startingOn: day, calendar: calendar)
    }
}

/// Toma una hora (de un DatePicker) y la sitúa justo después de `start`:
/// si es anterior o igual a la de inicio, cae al día siguiente (turnos de noche).
func endDate(time: Date, after start: Date, calendar: Calendar = .current) -> Date {
    let parts = calendar.dateComponents([.hour, .minute], from: time)
    var candidate = calendar.date(
        bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: start
    ) ?? time
    if candidate <= start {
        candidate = calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate
    }
    return candidate
}

/// Segundos que se solapan dos intervalos.
func overlapSeconds(_ a: DateInterval, _ b: DateInterval) -> TimeInterval {
    max(0, min(a.end, b.end).timeIntervalSince(max(a.start, b.start)))
}

// MARK: - Resúmenes

struct DaySummary: Identifiable {
    let day: Date
    /// Tiempo trabajado y pagado (descontado el descanso no retribuido). Es el que se compara con la jornada.
    let worked: TimeInterval
    /// Tiempo registrado tal cual (de entrada a salida).
    let registered: TimeInterval
    /// Horas nocturnas dentro del tiempo trabajado.
    let night: TimeInterval
    let expected: TimeInterval
    let mark: DayKind?
    /// Importe bruto de la jornada extra de ese día (0 si no es extra).
    var extraAmount: Double = 0
    /// Hay un turno todavía abierto que empezó este día.
    let isOpen: Bool

    var id: Date { day }
    var balance: TimeInterval { worked - expected }
    var overtime: TimeInterval { max(0, balance) }
    /// Registrado pero no retribuido (antes de la hora de pago o descanso no pagado).
    var unpaid: TimeInterval { max(0, registered - worked) }
}

struct PeriodTotals {
    var worked: TimeInterval = 0
    var registered: TimeInterval = 0
    var night: TimeInterval = 0
    var expected: TimeInterval = 0
    var overtime: TimeInterval = 0
    var daysWorked = 0
    var nightsWorked = 0
    var vacationDays = 0
    var sickDays = 0
    var holidayDays = 0
    var extraDays = 0
    /// Suma de los importes brutos fijos de las jornadas extra.
    var extraAmount: Double = 0

    var balance: TimeInterval { worked - expected }
    var unpaid: TimeInterval { max(0, registered - worked) }
}

enum Calc {
    /// Resumen día a día entre `first` y `last` (ambos incluidos).
    /// Cada tramo cuenta para el día en que empieza.
    static func summaries(
        from first: Date,
        to last: Date,
        entries: [TimeEntry],
        marks: [DayMark],
        rules: WorkRules,
        rests: [Stop] = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [DaySummary] {
        let firstDay = calendar.startOfDay(for: first)
        let lastDay = calendar.startOfDay(for: last)
        guard firstDay <= lastDay else { return [] }

        var entriesByDay: [Date: [TimeEntry]] = [:]
        for entry in entries {
            let day = calendar.startOfDay(for: entry.start)
            guard day >= firstDay, day <= lastDay else { continue }
            entriesByDay[day, default: []].append(entry)
        }

        var markByDay: [Date: DayKind] = [:]
        var amountByDay: [Date: Double] = [:]
        for mark in marks {
            let day = calendar.startOfDay(for: mark.day)
            if markByDay[day] == nil {
                markByDay[day] = mark.kind
                amountByDay[day] = mark.amount
            }
        }

        var result: [DaySummary] = []
        var cursor = firstDay
        while cursor <= lastDay {
            let mark = markByDay[cursor]
            let figures = dayFigures(day: cursor, entries: entriesByDay[cursor] ?? [], rules: rules, rests: rests, now: now, calendar: calendar)
            result.append(DaySummary(
                day: cursor,
                worked: figures.worked,
                registered: figures.registered,
                night: figures.night,
                expected: rules.expected(on: cursor, mark: mark, calendar: calendar),
                mark: mark,
                extraAmount: mark == .extra ? (amountByDay[cursor] ?? 0) : 0,
                isOpen: figures.isOpen
            ))
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }
        return result
    }

    /// Cifras de un día a partir de sus tramos.
    static func dayFigures(
        day: Date,
        entries: [TimeEntry],
        rules: WorkRules,
        rests: [Stop] = [],
        now: Date,
        calendar: Calendar
    ) -> (worked: TimeInterval, registered: TimeInterval, night: TimeInterval, isOpen: Bool) {
        guard !entries.isEmpty else { return (0, 0, 0, false) }
        let sorted = entries.sorted { $0.start < $1.start }

        let previousDay = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        let nextDay = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        let paidWindows = [previousDay, day].compactMap { rules.paidWindow(startingOn: $0, calendar: calendar) }
        let nightWindows = [previousDay, day, nextDay].compactMap { rules.nightWindow(startingOn: $0, calendar: calendar) }

        var registered: TimeInterval = 0
        var paid: TimeInterval = 0
        var night: TimeInterval = 0
        var isOpen = false
        // Descansos fichados de verdad: si el descanso no cuenta como trabajo se restan del tiempo pagado.
        let restIntervals = rules.breakCountsAsWork ? [] : mergedRests(rests, now: now)
        var realRest: TimeInterval = 0

        for entry in sorted {
            let end = entry.end ?? now
            guard end > entry.start else { continue }
            if entry.end == nil { isOpen = true }
            let interval = DateInterval(start: entry.start, end: end)
            registered += interval.duration

            var counted: [DateInterval] = [interval]
            if rules.hasPaidWindow {
                counted = paidWindows.compactMap { window in
                    let from = max(window.start, interval.start)
                    let to = min(window.end, interval.end)
                    return to > from ? DateInterval(start: from, end: to) : nil
                }
            }
            for piece in counted {
                var pieceRest: TimeInterval = 0
                var pieceRestNight: TimeInterval = 0
                for rest in restIntervals {
                    guard let cut = piece.intersection(with: rest) else { continue }
                    pieceRest += cut.duration
                    for window in nightWindows { pieceRestNight += overlapSeconds(cut, window) }
                }
                var pieceNight: TimeInterval = 0
                for window in nightWindows { pieceNight += overlapSeconds(piece, window) }
                paid += piece.duration - pieceRest
                night += max(0, pieceNight - pieceRestNight)
                realRest += pieceRest
            }
        }

        // Descanso configurado: solo si no hay descansos fichados. Se descuenta lo que falte
        // por descontar si no se ha fichado ya como pausa entre tramos. Si cuenta como trabajo, no se descuenta.
        if !rules.breakCountsAsWork, rules.breakMinutes > 0, paid > 0, realRest == 0 {
            var gaps: TimeInterval = 0
            for (previous, next) in zip(sorted, sorted.dropFirst()) {
                if let end = previous.end {
                    let gap = next.start.timeIntervalSince(end)
                    if gap > 0 && gap < 3 * 3600 { gaps += gap }
                }
            }
            let pending = max(0, Double(rules.breakMinutes) * 60 - gaps)
            let deduction = min(pending, paid)
            // Si el turno es de noche, el descanso cae en horas nocturnas.
            if night * 2 >= paid { night = max(0, night - deduction) }
            paid -= deduction
        }

        return (paid, registered, night, isOpen)
    }

    /// Descansos fichados (Stop de tipo "rest") fusionados y ordenados. Uno en curso llega hasta `now`.
    static func mergedRests(_ stops: [Stop], now: Date) -> [DateInterval] {
        let raw = stops
            .filter { $0.kind == "rest" }
            .map { DateInterval(start: $0.start, end: max($0.end ?? now, $0.start)) }
            .filter { $0.duration > 0 }
            .sorted { $0.start < $1.start }
        var merged: [DateInterval] = []
        for interval in raw {
            if let last = merged.last, interval.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    /// Totales del periodo. Para el balance solo cuentan los días ya pasados,
    /// y el día de hoy únicamente cuando ya se ha completado la jornada
    /// (así no sale un saldo negativo a media mañana). Un turno todavía abierto
    /// (por ejemplo, el de anoche que acaba esta madrugada) no cuenta hasta cerrarse.
    /// Los días de vacaciones, baja y festivo se cuentan todos (también los futuros).
    static func totals(_ days: [DaySummary], now: Date = Date(), calendar: Calendar = .current) -> PeriodTotals {
        let today = calendar.startOfDay(for: now)
        var totals = PeriodTotals()
        for day in days {
            switch day.mark {
            case .vacation?: totals.vacationDays += 1
            case .sick?: totals.sickDays += 1
            case .holiday?: totals.holidayDays += 1
            case .extra?:
                totals.extraDays += 1
                totals.extraAmount += day.extraAmount
            case nil: break
            }
            let counts = !day.isOpen && (day.day < today || (day.day == today && day.worked >= day.expected))
            guard counts else { continue }
            totals.worked += day.worked
            totals.registered += day.registered
            totals.night += day.night
            totals.expected += day.expected
            totals.overtime += day.overtime
            if day.worked > 0 { totals.daysWorked += 1 }
            if day.night >= 3 * 3600 { totals.nightsWorked += 1 }
        }
        return totals
    }
}

// MARK: - Avisos de descanso y jornada

/// Avisos orientativos. Nunca son una conclusión legal: invitan a revisar.
struct ComplianceIssue: Identifiable {
    enum Kind { case shortRest, longDay, noBreak, nightAverage }

    let kind: Kind
    let day: Date
    let value: Double
    var id: String { "\(kind)-\(day.timeIntervalSinceReferenceDate)" }

    var message: String {
        switch kind {
        case .shortRest:
            return LF("Descanso de solo %@ entre turnos (el Estatuto prevé 12 h). Revísalo.", Fmt.hm(value))
        case .longDay:
            return LF("Jornada de %@ (el límite ordinario es de 9 h salvo convenio). Revísalo.", Fmt.hm(value))
        case .noBreak:
            return L("Más de 6 h seguidas sin descanso registrado (corresponden 15 min). Revísalo.")
        case .nightAverage:
            return LF("Media nocturna de %@ en 15 días (el límite es de 8 h de media). Revísalo.", Fmt.hm(value))
        }
    }
}

enum Compliance {
    /// Avisos de los últimos `days` días. Solo orientativo.
    static func issues(
        entries: [TimeEntry],
        marks: [DayMark],
        rules: WorkRules,
        rests: [Stop] = [],
        days: Int = 30,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ComplianceIssue] {
        let today = calendar.startOfDay(for: now)
        guard let first = calendar.date(byAdding: .day, value: -days, to: today) else { return [] }
        let recent = entries.filter { $0.start >= first }.sorted { $0.start < $1.start }
        var issues: [ComplianceIssue] = []

        // Descanso entre jornadas
        for (previous, next) in zip(recent, recent.dropFirst()) {
            guard let end = previous.end else { continue }
            let gap = next.start.timeIntervalSince(end)
            let differentDay = calendar.startOfDay(for: previous.start) != calendar.startOfDay(for: next.start)
            if differentDay, gap >= 3 * 3600, gap < 12 * 3600 {
                issues.append(ComplianceIssue(kind: .shortRest, day: calendar.startOfDay(for: next.start), value: gap))
            }
        }

        // Jornada larga y descanso por día
        let summaries = Calc.summaries(from: first, to: today, entries: recent, marks: marks, rules: rules, rests: rests, now: now, calendar: calendar)
        for summary in summaries where !summary.isOpen {
            if summary.worked > 9 * 3600 + 60 {
                issues.append(ComplianceIssue(kind: .longDay, day: summary.day, value: summary.worked))
            }
        }
        if rules.breakMinutes < 15 {
            for entry in recent {
                guard let end = entry.end, end.timeIntervalSince(entry.start) > 6 * 3600 else { continue }
                let day = calendar.startOfDay(for: entry.start)
                let sameDay = recent.filter { calendar.startOfDay(for: $0.start) == day }
                let clocked = rests.contains { $0.kind == "rest" && $0.start >= entry.start && $0.start < end }
                if sameDay.count == 1, !clocked {
                    issues.append(ComplianceIssue(kind: .noBreak, day: day, value: 0))
                }
            }
        }

        // Media de trabajo nocturno en 15 días
        if let fifteenAgo = calendar.date(byAdding: .day, value: -15, to: today) {
            let nights = summaries.filter { $0.day >= fifteenAgo && !$0.isOpen && $0.night >= 3 * 3600 }
            if nights.count >= 3 {
                let average = nights.map(\.worked).reduce(0, +) / Double(nights.count)
                if average > 8 * 3600 + 60 {
                    issues.append(ComplianceIssue(kind: .nightAverage, day: today, value: average))
                }
            }
        }
        return issues.sorted { $0.day > $1.day }
    }
}

// MARK: - Formato

enum Fmt {
    /// "100,00 €"; en modo compacto sin decimales si es entero ("100 €").
    static func euros(_ value: Double, compact: Bool = false) -> String {
        if compact, value == value.rounded() { return "\(Int(value)) €" }
        return value.formatted(.number.precision(.fractionLength(2))) + " €"
    }

    /// "8 h 05 min"; con signo negativo si procede.
    static func hm(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        let absolute = abs(minutes)
        let sign = minutes < 0 ? "-" : ""
        return "\(sign)\(absolute / 60) h \(twoDigits(absolute % 60)) min"
    }

    /// Igual que `hm` pero con "+" delante si es positivo.
    static func signed(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes == 0 { return "0 h 00 min" }
        return (minutes > 0 ? "+" : "") + hm(seconds)
    }

    /// "8:05" para celdas pequeñas.
    static func compact(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return "\(minutes / 60):\(twoDigits(minutes % 60))"
    }

    /// "8:05:09" para el cronómetro del día.
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return "\(total / 3600):\(twoDigits((total % 3600) / 60)):\(twoDigits(total % 60))"
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}

// MARK: - Límites de la versión gratuita

enum Access {
    static let freeHistoryDays = 30

    /// En la versión gratuita solo se consultan los meses que tocan los últimos 30 días.
    static func isMonthAccessible(
        _ monthStart: Date,
        isPro: Bool,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Bool {
        if isPro { return true }
        let today = calendar.startOfDay(for: now)
        let cutoff = calendar.date(byAdding: .day, value: -freeHistoryDays, to: today) ?? today
        let monthEnd = calendar.date(byAdding: DateComponents(month: 1, day: -1), to: monthStart) ?? monthStart
        return monthEnd >= cutoff
    }
}

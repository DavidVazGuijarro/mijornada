import XCTest
@testable import MiJornada

final class CalcTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    /// Turno de noche: entra 19:40, pagan desde las 20:00, sale a las 05:00 del día siguiente, 1 h de descanso sin pagar.
    private var nightRules: WorkRules {
        WorkRules(
            dailyHours: 8,
            mask: 0b0011111,          // dom a jue (el día en que empieza el turno)
            nightStartMinutes: 22 * 60,
            nightEndMinutes: 6 * 60,
            paidFromMinutes: 20 * 60,
            paidToMinutes: 5 * 60,
            breakMinutes: 60,
            breakCountsAsWork: false
        )
    }

    func testNightShiftAcrossMidnight() {
        // Domingo 6 dic 2026, 19:40 a lunes 05:00
        let entry = TimeEntry(start: date(2026, 12, 6, 19, 40), end: date(2026, 12, 7, 5, 0))
        let figures = Calc.dayFigures(day: date(2026, 12, 6), entries: [entry], rules: nightRules, now: date(2026, 12, 7, 6), calendar: calendar)
        XCTAssertEqual(figures.registered, 9 * 3600 + 20 * 60, accuracy: 1)   // 9 h 20 min fichadas
        XCTAssertEqual(figures.worked, 8 * 3600, accuracy: 1)                  // 9 h pagadas menos 1 h de descanso
        XCTAssertEqual(figures.night, 6 * 3600, accuracy: 1)                   // 22:00-05:00 = 7 h, menos el descanso
        XCTAssertFalse(figures.isOpen)
    }

    func testUnpaidMinutesBeforePaidWindow() {
        var rules = nightRules
        rules.breakMinutes = 0
        let entry = TimeEntry(start: date(2026, 12, 6, 19, 40), end: date(2026, 12, 7, 5, 0))
        let summaries = Calc.summaries(from: date(2026, 12, 6), to: date(2026, 12, 6), entries: [entry], marks: [], rules: rules, now: date(2026, 12, 7, 6), calendar: calendar)
        XCTAssertEqual(summaries.first?.unpaid ?? 0, 20 * 60, accuracy: 1)
        XCTAssertEqual(summaries.first?.balance ?? 0, 1 * 3600, accuracy: 1)   // 9 h pagadas frente a 8 esperadas
    }

    func testShiftBelongsToStartDayAndWorkingDayFollowsStart() {
        let rules = nightRules
        // Domingo (empieza) es laborable; lunes sin turno propio también (empieza lun-jue), viernes y sábado no.
        XCTAssertGreaterThan(rules.expected(on: date(2026, 12, 6), mark: nil, calendar: calendar), 0)
        XCTAssertEqual(rules.expected(on: date(2026, 12, 11), mark: nil, calendar: calendar), 0)   // viernes
        XCTAssertEqual(rules.expected(on: date(2026, 12, 12), mark: nil, calendar: calendar), 0)   // sábado
    }

    func testOpenShiftDoesNotCountUntilClosed() {
        let entry = TimeEntry(start: date(2026, 12, 6, 19, 40), end: nil)
        let days = Calc.summaries(from: date(2026, 12, 6), to: date(2026, 12, 6), entries: [entry], marks: [], rules: nightRules, now: date(2026, 12, 7, 2), calendar: calendar)
        XCTAssertTrue(days[0].isOpen)
        let totals = Calc.totals(days, now: date(2026, 12, 7, 2), calendar: calendar)
        XCTAssertEqual(totals.worked, 0)      // el turno de anoche aún no cuenta
    }

    func testVacationDayHasNoExpectedHours() {
        XCTAssertEqual(nightRules.expected(on: date(2026, 12, 6), mark: .vacation, calendar: calendar), 0)
    }

    func testEndDateRollsToNextDay() {
        let start = date(2026, 12, 6, 20, 0)
        let end = endDate(time: date(2026, 12, 6, 5, 0), after: start, calendar: calendar)
        XCTAssertEqual(end, date(2026, 12, 7, 5, 0))
        let same = endDate(time: date(2026, 12, 6, 23, 0), after: start, calendar: calendar)
        XCTAssertEqual(same, date(2026, 12, 6, 23, 0))
    }

    func testShortRestWarning() {
        let first = TimeEntry(start: date(2026, 12, 6, 20), end: date(2026, 12, 7, 5))
        let second = TimeEntry(start: date(2026, 12, 7, 15), end: date(2026, 12, 7, 23))   // solo 10 h de descanso
        let issues = Compliance.issues(entries: [first, second], marks: [], rules: nightRules, days: 30, now: date(2026, 12, 8, 12), calendar: calendar)
        XCTAssertTrue(issues.contains { $0.kind == .shortRest })
    }

    func testNoRestWarningWhenRestIsEnough() {
        let first = TimeEntry(start: date(2026, 12, 6, 20), end: date(2026, 12, 7, 5))
        let second = TimeEntry(start: date(2026, 12, 7, 20), end: date(2026, 12, 8, 5))
        let issues = Compliance.issues(entries: [first, second], marks: [], rules: nightRules, days: 30, now: date(2026, 12, 9, 12), calendar: calendar)
        XCTAssertFalse(issues.contains { $0.kind == .shortRest })
    }

    // MARK: - Descansos fichados

    func testRealRestReplacesFixedBreak() {
        // Descanso real de 25 min a las 23:00: se descuenta ese y no la hora fija de los ajustes.
        let entry = TimeEntry(start: date(2026, 12, 6, 19, 40), end: date(2026, 12, 7, 5, 0))
        let rest = Stop(start: date(2026, 12, 6, 23, 0), end: date(2026, 12, 6, 23, 25), kind: "rest")
        let figures = Calc.dayFigures(day: date(2026, 12, 6), entries: [entry], rules: nightRules, rests: [rest], now: date(2026, 12, 7, 6), calendar: calendar)
        XCTAssertEqual(figures.worked, 9 * 3600 - 25 * 60, accuracy: 1)
        XCTAssertEqual(figures.night, 7 * 3600 - 25 * 60, accuracy: 1)
    }

    func testRestBeforePaidWindowOnlyDeductsPaidPart() {
        // 19:50 a 20:10: solo 10 minutos caen dentro del tramo pagado (desde las 20:00).
        let entry = TimeEntry(start: date(2026, 12, 6, 19, 40), end: date(2026, 12, 7, 5, 0))
        let rest = Stop(start: date(2026, 12, 6, 19, 50), end: date(2026, 12, 6, 20, 10), kind: "rest")
        let figures = Calc.dayFigures(day: date(2026, 12, 6), entries: [entry], rules: nightRules, rests: [rest], now: date(2026, 12, 7, 6), calendar: calendar)
        XCTAssertEqual(figures.worked, 9 * 3600 - 10 * 60, accuracy: 1)
    }

    func testWorkStopDoesNotDeductAndFixedBreakStillApplies() {
        let entry = TimeEntry(start: date(2026, 12, 6, 19, 40), end: date(2026, 12, 7, 5, 0))
        let stop = Stop(start: date(2026, 12, 6, 23, 0), end: date(2026, 12, 6, 23, 25), kind: "work")
        let figures = Calc.dayFigures(day: date(2026, 12, 6), entries: [entry], rules: nightRules, rests: [stop], now: date(2026, 12, 7, 6), calendar: calendar)
        XCTAssertEqual(figures.worked, 8 * 3600, accuracy: 1)
    }

    func testRestCountsAsWorkWhenConfigured() {
        var rules = nightRules
        rules.breakCountsAsWork = true
        let entry = TimeEntry(start: date(2026, 12, 6, 19, 40), end: date(2026, 12, 7, 5, 0))
        let rest = Stop(start: date(2026, 12, 6, 23, 0), end: date(2026, 12, 6, 23, 25), kind: "rest")
        let figures = Calc.dayFigures(day: date(2026, 12, 6), entries: [entry], rules: rules, rests: [rest], now: date(2026, 12, 7, 6), calendar: calendar)
        XCTAssertEqual(figures.worked, 9 * 3600, accuracy: 1)
    }

    func testOverlappingRestsAreNotCountedTwice() {
        let entry = TimeEntry(start: date(2026, 12, 6, 19, 40), end: date(2026, 12, 7, 5, 0))
        let first = Stop(start: date(2026, 12, 6, 23, 0), end: date(2026, 12, 6, 23, 30), kind: "rest")
        let second = Stop(start: date(2026, 12, 6, 23, 20), end: date(2026, 12, 6, 23, 40), kind: "rest")
        let figures = Calc.dayFigures(day: date(2026, 12, 6), entries: [entry], rules: nightRules, rests: [first, second], now: date(2026, 12, 7, 6), calendar: calendar)
        XCTAssertEqual(figures.worked, 9 * 3600 - 40 * 60, accuracy: 1)
    }

    // MARK: - Bloqueo de inicio

    func testStartLockAfterNightShiftEndsAtNextStartTime() {
        // Acaba el lunes a las 05:11: la siguiente jornada, el lunes a las 19:40.
        let next = StartLock.nextStart(after: date(2026, 12, 7, 5, 11), minutes: 19 * 60 + 40, calendar: calendar)
        XCTAssertEqual(next, date(2026, 12, 7, 19, 40))
    }

    func testStartLockAfterStartTimeMovesToNextDay() {
        // Acaba a las 20:30, ya pasada la hora de inicio de hoy: hasta mañana.
        let next = StartLock.nextStart(after: date(2026, 12, 7, 20, 30), minutes: 19 * 60 + 40, calendar: calendar)
        XCTAssertEqual(next, date(2026, 12, 8, 19, 40))
    }

    func testStartLockForDayShift() {
        let next = StartLock.nextStart(after: date(2026, 12, 7, 16, 0), minutes: 8 * 60, calendar: calendar)
        XCTAssertEqual(next, date(2026, 12, 8, 8, 0))
    }
}

import XCTest
@testable import MiJornada

final class ZoneTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private func date(_ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2025, month: 10, day: d, hour: h, minute: min))!
    }

    /// Sin ventana de pago ni descanso fijo: cuenta todo el tramo.
    private var plainRules: WorkRules {
        WorkRules(
            dailyHours: 8, mask: 0b0111110,
            nightStartMinutes: 22 * 60, nightEndMinutes: 6 * 60,
            paidFromMinutes: -1, paidToMinutes: -1,
            breakMinutes: 0, breakCountsAsWork: false
        )
    }

    // MARK: - Geometría

    /// Un cuadrilátero irregular sobre Barcelona.
    private let polygon = [
        ZonePoint(lat: 41.45, lon: 2.20),
        ZonePoint(lat: 41.45, lon: 2.10),
        ZonePoint(lat: 41.36, lon: 2.08),
        ZonePoint(lat: 41.34, lon: 2.18)
    ]

    func testPointInsideAndOutsidePolygon() {
        XCTAssertTrue(ZoneGeometry.contains(polygon, lat: 41.40, lon: 2.15))
        XCTAssertFalse(ZoneGeometry.contains(polygon, lat: 41.47, lon: 2.15))   // al norte
        XCTAssertFalse(ZoneGeometry.contains(polygon, lat: 41.40, lon: 2.25))   // al este (Badalona)
        XCTAssertFalse(ZoneGeometry.contains(polygon, lat: 41.30, lon: 2.15))   // al sur
    }

    func testCircleZoneUsesRadius() {
        let place = WorkPlace(name: "Zona", lat: 41.40, lon: 2.15, radius: 5_000, isZone: true)
        XCTAssertTrue(ZoneGeometry.contains(place, lat: 41.41, lon: 2.16))
        XCTAssertFalse(ZoneGeometry.contains(place, lat: 41.50, lon: 2.15))
    }

    func testSetPolygonUsesEnclosingCircle() {
        var place = WorkPlace(name: "Zona", lat: 0, lon: 0, radius: 100, isZone: true)
        place.setPolygon(polygon)
        XCTAssertTrue(place.hasPolygon)
        for point in polygon {
            let distance = ZoneGeometry.distance(lat1: place.lat, lon1: place.lon, lat2: point.lat, lon2: point.lon)
            XCTAssertLessThanOrEqual(distance, place.radius + 1)
        }
        XCTAssertTrue(ZoneGeometry.contains(place, lat: 41.40, lon: 2.15))
    }

    func testPolygonAreaAndUsable() {
        XCTAssertGreaterThan(ZoneGeometry.area(of: polygon), 50_000_000)
        XCTAssertTrue(ZoneGeometry.isUsable(polygon))
        let tiny = [ZonePoint(lat: 41.40, lon: 2.15), ZonePoint(lat: 41.40001, lon: 2.15), ZonePoint(lat: 41.40, lon: 2.15001)]
        XCTAssertFalse(ZoneGeometry.isUsable(tiny))
        XCTAssertFalse(ZoneGeometry.isUsable([polygon[0], polygon[1]]))
    }

    func testSimplifyKeepsShapeAndLimitsPoints() {
        // Un círculo de 400 puntos se reduce mucho sin perder la forma.
        let ring = (0..<400).map { index -> ZonePoint in
            let angle = Double(index) / 400 * 2 * Double.pi
            return ZonePoint(lat: 41.40 + 0.05 * sin(angle), lon: 2.15 + 0.065 * cos(angle))
        }
        let reduced = ZoneGeometry.reduce(ring, maxCount: 40)
        XCTAssertLessThanOrEqual(reduced.count, 40)
        XCTAssertGreaterThanOrEqual(reduced.count, 8)
        XCTAssertTrue(ZoneGeometry.contains(reduced, lat: 41.40, lon: 2.15))
        XCTAssertFalse(ZoneGeometry.contains(reduced, lat: 41.47, lon: 2.15))
    }

    func testOldSavedPlacesStillDecode() throws {
        let json = #"[{"id":"6B29FC40-CA47-4067-B31D-00DD010662DA","name":"Base","lat":41.4,"lon":2.2,"radius":150,"isZone":false}]"#
        let places = try JSONDecoder().decode([WorkPlace].self, from: Data(json.utf8))
        XCTAssertEqual(places.count, 1)
        XCTAssertFalse(places[0].hasPolygon)
    }

    // MARK: - Tiempo fuera de zona

    func testPeriodsPairLeavesAndReturns() {
        let marks = [
            ZoneTime.Mark(time: date(9, 22), leaving: true),
            ZoneTime.Mark(time: date(9, 23), leaving: false),
            ZoneTime.Mark(time: date(10, 2), leaving: true)
        ]
        let periods = ZoneTime.periods(marks, now: date(10, 3))
        XCTAssertEqual(periods.count, 2)
        XCTAssertEqual(periods[0].duration, 3600)
        XCTAssertEqual(periods[1].duration, 3600)   // sigues fuera: llega hasta ahora
    }

    func testRepeatedLeavesAndStrayReturnsAreIgnored() {
        let marks = [
            ZoneTime.Mark(time: date(9, 21), leaving: false),   // vuelta sin salida
            ZoneTime.Mark(time: date(9, 22), leaving: true),
            ZoneTime.Mark(time: date(9, 22, 30), leaving: true),   // salida repetida
            ZoneTime.Mark(time: date(9, 23), leaving: false)
        ]
        let periods = ZoneTime.periods(marks, now: date(10, 3))
        XCTAssertEqual(periods.count, 1)
        XCTAssertEqual(periods[0].start, date(9, 22))
        XCTAssertEqual(periods[0].end, date(9, 23))
    }

    func testOutsideTimeWithoutServiceIsCounted() {
        let entry = TimeEntry(start: date(9, 20), end: date(10, 5))
        let outside = [DateInterval(start: date(9, 23), end: date(10, 0, 30))]
        let figures = ZoneTime.figures(day: date(9, 0), entries: [entry], rules: plainRules, outside: outside, services: [], now: date(10, 6), calendar: calendar)
        XCTAssertEqual(figures.outside, 90 * 60)
        XCTAssertEqual(figures.withService, 0)
    }

    func testServiceInsideOutsidePeriodIsNotOutsideTime() {
        // Sales con un pasajero (servicio 23:00-23:40), lo dejas fuera de la zona y vuelves sin servicio hasta las 00:30.
        let entry = TimeEntry(start: date(9, 20), end: date(10, 5))
        let outside = [DateInterval(start: date(9, 23), end: date(10, 0, 30))]
        let services = [DateInterval(start: date(9, 23), end: date(9, 23, 40))]
        let figures = ZoneTime.figures(day: date(9, 0), entries: [entry], rules: plainRules, outside: outside, services: services, now: date(10, 6), calendar: calendar)
        XCTAssertEqual(figures.withService, 40 * 60)
        XCTAssertEqual(figures.outside, 50 * 60)
    }

    func testRestsInsideOutsidePeriodAreNotCountedTwice() {
        let entry = TimeEntry(start: date(9, 20), end: date(10, 5))
        let outside = [DateInterval(start: date(9, 23), end: date(10, 0, 30))]
        let rest = Stop(start: date(9, 23, 30), end: date(10, 0), kind: "rest")
        let figures = ZoneTime.figures(day: date(9, 0), entries: [entry], rules: plainRules, rests: [rest], outside: outside, services: [], now: date(10, 6), calendar: calendar)
        XCTAssertEqual(figures.outside, 60 * 60)   // 90 min fuera menos 30 min de descanso
    }

    func testOutsideTimeOnlyCountsInsideTheShift() {
        let entry = TimeEntry(start: date(9, 20), end: date(10, 5))
        // Sigues fuera cuando acaba el turno: solo cuenta hasta la salida.
        let outside = [DateInterval(start: date(10, 4), end: date(10, 9))]
        let figures = ZoneTime.figures(day: date(9, 0), entries: [entry], rules: plainRules, outside: outside, services: [], now: date(10, 10), calendar: calendar)
        XCTAssertEqual(figures.outside, 60 * 60)
    }

    func testServiceIntervalsMergeAndUseOnlyServiceStops() {
        let stops = [
            Stop(start: date(9, 22), end: date(9, 22, 30), kind: "service"),
            Stop(start: date(9, 22, 20), end: date(9, 23), kind: "service"),
            Stop(start: date(9, 21), end: date(9, 21, 30), kind: "rest")
        ]
        let merged = ZoneTime.serviceIntervals(stops, now: date(10, 0))
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].duration, 3600)
    }

    func testServicesDoNotReduceWorkedTime() {
        // Un servicio no es un descanso: no descuenta nada del tiempo pagado.
        let entry = TimeEntry(start: date(9, 20), end: date(10, 4))
        let service = Stop(start: date(9, 22), end: date(9, 23), kind: "service")
        let figures = Calc.dayFigures(day: date(9, 0), entries: [entry], rules: plainRules, rests: [service], now: date(10, 6), calendar: calendar)
        XCTAssertEqual(figures.worked, 8 * 3600)
    }

    func testReturnToZoneCountsAsWorkOnlyIfMarked() {
        // Acabas un servicio a las 23:30 fuera de la zona y entras en ella a las 00:30.
        let entry = TimeEntry(start: date(9, 20), end: date(10, 5))
        let outside = [DateInterval(start: date(9, 23), end: date(10, 0, 30))]
        let service = Stop(start: date(9, 23), end: date(9, 23, 30), kind: "service")

        // Sin pulsar "Vuelta a zona de trabajo": la hora del regreso es tiempo fuera de zona.
        let unmarked = ZoneTime.figures(
            day: date(9, 0), entries: [entry], rules: plainRules, outside: outside,
            services: ZoneTime.serviceIntervals([service], now: date(10, 6)), now: date(10, 6), calendar: calendar
        )
        XCTAssertEqual(unmarked.outside, 60 * 60)

        // Pulsándola a las 23:35 y llegando a las 00:30: solo cuenta fuera el rato entre el fin del servicio y el botón.
        let comeback = Stop(start: date(9, 23, 35), end: date(10, 0, 30), kind: "return")
        let marked = ZoneTime.figures(
            day: date(9, 0), entries: [entry], rules: plainRules, outside: outside,
            services: ZoneTime.serviceIntervals([service, comeback], now: date(10, 6)), now: date(10, 6), calendar: calendar
        )
        XCTAssertEqual(marked.outside, 5 * 60)
        XCTAssertEqual(marked.withService, 85 * 60)
    }

    func testReturnStopsDoNotReduceWorkedTime() {
        let entry = TimeEntry(start: date(9, 20), end: date(10, 4))
        let comeback = Stop(start: date(9, 22), end: date(9, 23), kind: "return")
        let figures = Calc.dayFigures(day: date(9, 0), entries: [entry], rules: plainRules, rests: [comeback], now: date(10, 6), calendar: calendar)
        XCTAssertEqual(figures.worked, 8 * 3600)
    }
}

final class ExtraDayTests: XCTestCase {
    func testExtraDaysTotalAmount() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        let first = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let last = calendar.date(from: DateComponents(year: 2026, month: 12, day: 31))!
        let a = DayMark(day: calendar.date(from: DateComponents(year: 2026, month: 12, day: 8))!, kind: .extra, amount: 100)
        let b = DayMark(day: calendar.date(from: DateComponents(year: 2026, month: 12, day: 25))!, kind: .extra, amount: 90)
        let c = DayMark(day: calendar.date(from: DateComponents(year: 2026, month: 12, day: 6))!, kind: .holiday)
        let days = Calc.summaries(from: first, to: last, entries: [], marks: [a, b, c], rules: WorkRules(dailyHours: 8, mask: 0b0111110, nightStartMinutes: 22 * 60, nightEndMinutes: 6 * 60, paidFromMinutes: -1, paidToMinutes: -1, breakMinutes: 0, breakCountsAsWork: false), rests: [], now: last, calendar: calendar)
        let totals = Calc.totals(days, now: last, calendar: calendar)
        XCTAssertEqual(totals.extraDays, 2)
        XCTAssertEqual(totals.extraAmount, 190, accuracy: 0.001)
        XCTAssertEqual(totals.holidayDays, 1)
        XCTAssertEqual(days.first { $0.mark == .extra }?.expected, 0)
    }
}

final class EarlyStartTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar
    }()

    private var rules: WorkRules {
        // Domingo a jueves (bit 0 = domingo): viernes y sábado no se trabajan.
        WorkRules(
            dailyHours: 8, mask: 0b0011111,
            nightStartMinutes: 22 * 60, nightEndMinutes: 6 * 60,
            paidFromMinutes: -1, paidToMinutes: -1,
            breakMinutes: 0, breakCountsAsWork: false
        )
    }

    private func date(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!
    }

    func testBeforeStartAsksReason() {
        // Jueves 10 de diciembre a las 12:00; el turno empieza a las 19:40.
        let result = EarlyStart.check(now: date(10, 12), startMinutes: 19 * 60 + 40, rules: rules, mark: nil, calendar: calendar)
        XCTAssertEqual(result, .beforeStart(date(10, 19, 40)))
    }

    func testAfterStartDoesNotAsk() {
        XCTAssertNil(EarlyStart.check(now: date(10, 20, 5), startMinutes: 19 * 60 + 40, rules: rules, mark: nil, calendar: calendar))
    }

    func testNoStartConfiguredDoesNotAsk() {
        XCTAssertNil(EarlyStart.check(now: date(10, 12), startMinutes: nil, rules: rules, mark: nil, calendar: calendar))
    }

    func testMarkedDayAsks() {
        XCTAssertEqual(EarlyStart.check(now: date(10, 22), startMinutes: 19 * 60, rules: rules, mark: .holiday, calendar: calendar), .markedDay(.holiday))
        XCTAssertNil(EarlyStart.check(now: date(10, 22), startMinutes: 19 * 60, rules: rules, mark: .extra, calendar: calendar))
    }
}

final class DayStatusTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar
    }()

    private func day(_ d: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: d))! }

    func testStatuses() {
        // Domingo a jueves se trabaja. Hoy: jueves 10.
        let rules = WorkRules(dailyHours: 8, mask: 0b0011111)
        let today = day(10)
        func summary(_ d: Int, worked: TimeInterval = 0, mark: DayKind? = nil) -> DaySummary {
            DaySummary(day: day(d), worked: worked, registered: worked, night: 0, expected: 8 * 3600, mark: mark, isOpen: false)
        }
        XCTAssertEqual(DayStatus.of(summary(9, worked: 8 * 3600), today: today, rules: rules, calendar: calendar), .worked)
        XCTAssertEqual(DayStatus.of(summary(8, mark: .vacation), today: today, rules: rules, calendar: calendar), .absence)
        XCTAssertEqual(DayStatus.of(summary(12, mark: .extra), today: today, rules: rules, calendar: calendar), .extra)
        XCTAssertEqual(DayStatus.of(summary(14), today: today, rules: rules, calendar: calendar), .pending)   // lunes
        XCTAssertEqual(DayStatus.of(summary(11), today: today, rules: rules, calendar: calendar), .none)      // viernes
        XCTAssertEqual(DayStatus.of(summary(7), today: today, rules: rules, calendar: calendar), .none)       // pasado sin trabajo
    }
}

final class DrawnBaseTests: XCTestCase {
    // Rectángulo de unos 60 x 40 m.
    private let base = [
        ZonePoint(lat: 41.3700, lon: 2.2000), ZonePoint(lat: 41.3700, lon: 2.2008),
        ZonePoint(lat: 41.3704, lon: 2.2008), ZonePoint(lat: 41.3704, lon: 2.2000)
    ]

    func testSmallBaseIsUsable() {
        XCTAssertTrue(ZoneGeometry.isUsable(base))
    }

    func testEdgeDistance() {
        // Unos 22 m al sur del borde inferior.
        let d = ZoneGeometry.edgeDistance(base, lat: 41.3698, lon: 2.2004)
        XCTAssertEqual(d, 22, accuracy: 3)
        XCTAssertLessThan(ZoneGeometry.edgeDistance(base, lat: 41.3700, lon: 2.2004), 1)
    }
}

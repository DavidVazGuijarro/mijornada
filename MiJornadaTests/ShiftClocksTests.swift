import XCTest
@testable import MiJornada

final class ShiftClocksTests: XCTestCase {
    private func date(_ day: Int, _ h: Int, _ m: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!
    }

    func testRestIsSubtractedAndIncidentCountsAsWork() {
        let entry = TimeEntry(start: date(6, 19, 40), end: date(7, 5, 11))                 // 9 h 31 min
        let rest = Stop(start: date(7, 0, 0), end: date(7, 0, 30), kind: "rest")           // 30 min
        let pending = Stop(start: date(7, 2, 0), end: date(7, 2, 12), kind: "pending")     // 12 min
        let incident = Incident(start: date(7, 3, 0), end: date(7, 3, 45), text: "Aver\u{00ED}a")
        let clocks = ShiftClocks.compute(entries: [entry], stops: [rest, pending], incidents: [incident], now: date(7, 6))
        XCTAssertEqual(clocks.registered, 9 * 3600 + 31 * 60, accuracy: 1)
        XCTAssertEqual(clocks.rest, 30 * 60, accuracy: 1)
        XCTAssertEqual(clocks.pending, 12 * 60, accuracy: 1)
        XCTAssertEqual(clocks.incident, 45 * 60, accuracy: 1)
        XCTAssertEqual(clocks.worked, 9 * 3600 + 1 * 60, accuracy: 1)   // registrado menos descanso
    }

    func testOpenIncidentKeepsRunning() {
        let entry = TimeEntry(start: date(6, 20), end: nil)
        let incident = Incident(start: date(6, 22), end: nil, text: "x")
        let clocks = ShiftClocks.compute(entries: [entry], stops: [], incidents: [incident], now: date(6, 23))
        XCTAssertEqual(clocks.incident, 3600, accuracy: 1)
    }

    func testStopOutsideShiftIsIgnored() {
        let entry = TimeEntry(start: date(6, 20), end: date(7, 5))
        let stop = Stop(start: date(7, 6), end: date(7, 7), kind: "rest")
        let clocks = ShiftClocks.compute(entries: [entry], stops: [stop], incidents: [], now: date(7, 8))
        XCTAssertEqual(clocks.rest, 0)
    }
}

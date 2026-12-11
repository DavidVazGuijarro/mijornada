import XCTest
@testable import MiJornada

final class BreakdownTests: XCTestCase {
    func testBreakdownSplitsShift() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = start.addingTimeInterval(9 * 3600)
        let entry = TimeEntry(start: start, end: end)
        let rest = Stop(start: start.addingTimeInterval(3 * 3600), end: start.addingTimeInterval(3 * 3600 + 1800), kind: "rest")
        let leave = BaseEvent(time: start.addingTimeInterval(1200), leaving: true)
        let result = ShiftBreakdown.compute(entries: [entry], rests: [rest], incidents: [], baseEvents: [leave],
                                            outsideZone: 600, isVehicle: true, now: end)
        XCTAssertEqual(result.presence, 9 * 3600, accuracy: 1)
        XCTAssertEqual(result.rest, 1800, accuracy: 1)
        XCTAssertEqual(result.noVehicle, 1200, accuracy: 1)
        XCTAssertEqual(result.cleaning, 1200, accuracy: 1)
        XCTAssertEqual(result.effective, 9 * 3600 - 1800 - 1200 - 1200 - 600, accuracy: 1)
    }
}

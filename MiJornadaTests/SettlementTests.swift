import XCTest
@testable import MiJornada

final class SettlementTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return calendar
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d))!
    }

    func testUnfairDismissalWith14Payments() throws {
        let input = SettlementInput(
            annualGross: 24_000, payments: 14,
            start: date(2022, 3, 1), end: date(2026, 12, 10),
            kind: .unfair, vacationDaysPending: 5, vacationUnit: .working
        )
        let result = try XCTUnwrap(Settlement.compute(input, calendar: calendar))
        XCTAssertEqual(result.pendingSalary, 571.43, accuracy: 0.01)
        XCTAssertEqual(result.extraPay, 1_518.63, accuracy: 0.01)
        XCTAssertEqual(result.vacationPay, 461.54, accuracy: 0.01)
        XCTAssertEqual(result.severance, 10_379.67, accuracy: 0.01)
        XCTAssertFalse(result.severanceCapped)
    }

    func testSeveranceCapAt24Months() throws {
        let input = SettlementInput(
            annualGross: 24_000, payments: 12,
            start: date(2000, 1, 1), end: date(2026, 12, 10),
            kind: .unfair, vacationDaysPending: 0, vacationUnit: .working
        )
        let result = try XCTUnwrap(Settlement.compute(input, calendar: calendar))
        XCTAssertTrue(result.severanceCapped)
        XCTAssertEqual(result.severance, 48_000, accuracy: 0.01)   // 24 mensualidades de 2.000 €
    }

    func testVoluntaryHasNoSeverance() throws {
        let input = SettlementInput(
            annualGross: 18_000, payments: 12,
            start: date(2024, 1, 1), end: date(2026, 6, 30),
            kind: .voluntary, vacationDaysPending: 0, vacationUnit: .natural
        )
        let result = try XCTUnwrap(Settlement.compute(input, calendar: calendar))
        XCTAssertEqual(result.severance, 0)
    }

    func testInvalidInputReturnsNil() {
        let input = SettlementInput(
            annualGross: 0, payments: 12,
            start: date(2024, 1, 1), end: date(2026, 6, 30),
            kind: .voluntary, vacationDaysPending: 0, vacationUnit: .natural
        )
        XCTAssertNil(Settlement.compute(input, calendar: calendar))
    }
}

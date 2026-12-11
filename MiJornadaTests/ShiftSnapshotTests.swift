import XCTest
@testable import MiJornada

final class ShiftSnapshotTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func testToggleStartsAndFinishes() {
        var snapshot = ShiftSnapshot()
        snapshot.apply(ShiftCommand(kind: .toggle, time: t0))
        XCTAssertTrue(snapshot.isWorking)
        XCTAssertEqual(snapshot.start, t0)
        snapshot.apply(ShiftCommand(kind: .toggle, time: t0.addingTimeInterval(3600)))
        XCTAssertFalse(snapshot.isWorking)
        XCTAssertNil(snapshot.start)
    }

    func testRestPausesWorkedTime() {
        var snapshot = ShiftSnapshot()
        snapshot.apply(ShiftCommand(kind: .toggle, time: t0))
        snapshot.apply(ShiftCommand(kind: .rest, time: t0.addingTimeInterval(3600)))      // descanso a la hora
        XCTAssertTrue(snapshot.onRest)
        XCTAssertEqual(snapshot.workedFrozen ?? 0, 3600, accuracy: 0.5)
        snapshot.apply(ShiftCommand(kind: .rest, time: t0.addingTimeInterval(3600 + 1800))) // 30 min de descanso
        XCTAssertFalse(snapshot.onRest)
        XCTAssertEqual(snapshot.restClosed, 1800, accuracy: 0.5)
        // El cronómetro trabajado arranca "como si" el turno hubiera empezado 30 min más tarde.
        XCTAssertEqual(snapshot.workedAnchor, t0.addingTimeInterval(1800))
    }

    func testIncidentCountsClosedTime() {
        var snapshot = ShiftSnapshot()
        snapshot.apply(ShiftCommand(kind: .toggle, time: t0))
        snapshot.apply(ShiftCommand(kind: .incident, time: t0.addingTimeInterval(600)))
        XCTAssertTrue(snapshot.onIncident)
        snapshot.apply(ShiftCommand(kind: .incidentEnd, time: t0.addingTimeInterval(1500)))
        XCTAssertFalse(snapshot.onIncident)
        XCTAssertEqual(snapshot.incidentClosed, 900, accuracy: 0.5)
    }

    func testFinishClosesRestAndIncident() {
        var snapshot = ShiftSnapshot()
        snapshot.apply(ShiftCommand(kind: .toggle, time: t0))
        snapshot.apply(ShiftCommand(kind: .rest, time: t0.addingTimeInterval(100)))
        snapshot.apply(ShiftCommand(kind: .finish, time: t0.addingTimeInterval(200)))
        XCTAssertFalse(snapshot.isWorking)
        XCTAssertFalse(snapshot.onRest)
    }

    func testRestWithoutShiftIsIgnored() {
        var snapshot = ShiftSnapshot()
        snapshot.apply(ShiftCommand(kind: .rest, time: t0))
        XCTAssertFalse(snapshot.onRest)
    }

    func testBaseCommandsTrackPlace() {
        var snapshot = ShiftSnapshot()
        XCTAssertFalse(snapshot.inBase)
        snapshot.apply(ShiftCommand(kind: .baseEnter, time: t0))
        XCTAssertTrue(snapshot.inBase)
        XCTAssertFalse(snapshot.isWorking)   // llegar a base no ficha por sí solo
        snapshot.apply(ShiftCommand(kind: .baseLeave, time: t0.addingTimeInterval(60)))
        XCTAssertFalse(snapshot.inBase)
    }

    func testClosedShiftCannotRestartUntilUnlocked() {
        var snapshot = ShiftSnapshot()
        snapshot.startLockedUntil = t0.addingTimeInterval(3600)
        snapshot.apply(ShiftCommand(kind: .toggle, time: t0))                         // bloqueado: no hace nada
        XCTAssertFalse(snapshot.isWorking)
        snapshot.apply(ShiftCommand(kind: .toggle, time: t0.addingTimeInterval(3600))) // ya es la hora
        XCTAssertTrue(snapshot.isWorking)
    }
}

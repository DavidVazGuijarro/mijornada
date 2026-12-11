import XCTest
@testable import MiJornada

final class TripTests: XCTestCase {
    private let base = 1_000_000.0

    /// Puntos en línea recta hacia el este a velocidad constante (m/s), uno por segundo.
    private func line(seconds: Int, speed: Double, from t0: Double, lon0: Double = 2.0) -> [TripPoint] {
        let metersPerDegree = 111_320 * cos(41.0 * .pi / 180)
        return (0...seconds).map { i in
            TripPoint(t: t0 + Double(i), lat: 41.0, lon: lon0 + speed * Double(i) / metersPerDegree, speed: speed, acc: 5)
        }
    }

    func testDistanceAndSpeed() {
        let points = line(seconds: 100, speed: 10, from: base)
        let info = TripStats.summary(points: points, start: Date(timeIntervalSinceReferenceDate: base), end: Date(timeIntervalSinceReferenceDate: base + 100))
        XCTAssertEqual(info.distance, 1000, accuracy: 10)
        XCTAssertEqual(info.maxSpeed, 10, accuracy: 0.5)
        XCTAssertEqual(info.averageSpeed, 10, accuracy: 0.5)
        XCTAssertTrue(info.stops.isEmpty)
    }

    func testStopDetected() {
        var points = line(seconds: 30, speed: 10, from: base)
        let last = points[points.count - 1]
        // 90 s parado en el mismo sitio
        for i in 1...90 {
            points.append(TripPoint(t: last.t + Double(i), lat: last.lat, lon: last.lon, speed: 0, acc: 5))
        }
        let info = TripStats.summary(points: points, start: Date(timeIntervalSinceReferenceDate: base), end: Date(timeIntervalSinceReferenceDate: base + 120))
        XCTAssertEqual(info.stops.count, 1)
        XCTAssertEqual(info.stops[0].duration, 90, accuracy: 2)
        XCTAssertEqual(info.stoppedTime, 90, accuracy: 2)
        XCTAssertGreaterThan(info.movingAverageSpeed, info.averageSpeed)
    }

    func testShortStopIgnored() {
        var points = line(seconds: 20, speed: 10, from: base)
        let last = points[points.count - 1]
        for i in 1...20 {
            points.append(TripPoint(t: last.t + Double(i), lat: last.lat, lon: last.lon, speed: 0, acc: 5))
        }
        let info = TripStats.summary(points: points, start: Date(timeIntervalSinceReferenceDate: base), end: Date(timeIntervalSinceReferenceDate: base + 40))
        XCTAssertTrue(info.stops.isEmpty)
    }

    func testGpsJumpDiscardedAndBadAccuracyFiltered() {
        var points = line(seconds: 10, speed: 10, from: base)
        points.append(TripPoint(t: base + 11, lat: 42.0, lon: 2.0, speed: -1, acc: 5))   // salto de 100 km
        points.append(TripPoint(t: base + 12, lat: 41.0, lon: 2.0, speed: 10, acc: 500))  // sin precisión
        let info = TripStats.summary(points: points, start: Date(timeIntervalSinceReferenceDate: base), end: Date(timeIntervalSinceReferenceDate: base + 12))
        XCTAssertLessThan(info.distance, 200)
        XCTAssertLessThan(info.maxSpeed, 70)
    }

    func testRouteRoundTrip() {
        let points = line(seconds: 5, speed: 8, from: base)
        let data = TripRoute.encode(points.map { $0.rounded() })
        let back = TripRoute.decode(data)
        XCTAssertEqual(back.count, points.count)
        XCTAssertEqual(back[3].lat, points[3].lat, accuracy: 0.000001)
        XCTAssertEqual(TripRoute.decode(Data()).count, 0)
    }

    func testSpeedSamplesLimited() {
        let points = line(seconds: 1000, speed: 10, from: base)
        let samples = TripStats.speedSamples(points: points, maxCount: 100)
        XCTAssertEqual(samples.count, 100)
        XCTAssertEqual(samples[50].kmh, 36, accuracy: 2)
    }
}

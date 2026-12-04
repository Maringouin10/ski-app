import XCTest
@testable import SkiCore

/// Génère des traces de ski synthétiques (1 point par seconde).
struct TrackBuilder {
    private(set) var points: [TrackPoint] = []
    var time = Date(timeIntervalSince1970: 1_700_000_000)
    var latitude = 45.0
    var longitude = 6.0
    var altitude: Double
    var source: TrackPoint.Source = .phone
    private var seed: UInt64 = 42

    init(altitude: Double = 1500) {
        self.altitude = altitude
    }

    /// Bruit pseudo-aléatoire déterministe dans [-amplitude, amplitude].
    mutating func noise(_ amplitude: Double) -> Double {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        let unit = Double(seed >> 11) / Double(1 << 53)
        return (unit * 2 - 1) * amplitude
    }

    mutating func move(seconds: Int, speed: Double, verticalSpeed: Double, altitudeNoise: Double = 2) {
        for _ in 0..<seconds {
            time += 1
            latitude += speed / 111_111
            altitude += verticalSpeed
            points.append(TrackPoint(
                timestamp: time,
                latitude: latitude,
                longitude: longitude,
                altitude: altitude + noise(altitudeNoise),
                speed: speed,
                horizontalAccuracy: 5,
                source: source
            ))
        }
    }

    /// Une boucle : attente, télésiège (+300 m), descente (-300 m).
    mutating func lap(runSpeed: Double = 12) {
        move(seconds: 60, speed: 0, verticalSpeed: 0)         // file d'attente
        move(seconds: 400, speed: 4, verticalSpeed: 0.75)     // télésiège
        move(seconds: 30, speed: 0, verticalSpeed: 0)         // en haut
        move(seconds: 200, speed: runSpeed, verticalSpeed: -1.5) // descente
    }
}

final class RunDetectionTests: XCTestCase {
    func testCountsRunsOnSimpleDay() {
        var builder = TrackBuilder()
        for _ in 0..<3 { builder.lap() }
        let analysis = TrackAnalyzer.analyze(builder.points)

        XCTAssertEqual(analysis.runCount, 3)
        XCTAssertEqual(analysis.lifts.count, 3)
        XCTAssertEqual(analysis.maxSpeed, 12, accuracy: 0.01)
        XCTAssertEqual(analysis.verticalDrop, 900, accuracy: 45)
        for run in analysis.runs {
            XCTAssertEqual(run.duration, 200, accuracy: 15)
            XCTAssertEqual(run.distance, 12 * 200, accuracy: 150)
        }
    }

    func testIgnoresGPSSpeedSpike() {
        var builder = TrackBuilder()
        builder.lap(runSpeed: 15)
        let spikeIndex = builder.points.count - 100
        var points = builder.points
        points[spikeIndex].speed = 55 // pic isolé à ~200 km/h
        let analysis = TrackAnalyzer.analyze(points)

        XCTAssertEqual(analysis.runCount, 1)
        XCTAssertEqual(analysis.maxSpeed, 15, accuracy: 0.01)
    }

    func testBumpInTheMiddleOfARunDoesNotSplitIt() {
        var builder = TrackBuilder()
        builder.move(seconds: 400, speed: 4, verticalSpeed: 0.75)
        builder.move(seconds: 100, speed: 12, verticalSpeed: -1.5)
        builder.move(seconds: 25, speed: 5, verticalSpeed: 1.0)   // remonte 25 m (bosse, poussée)
        builder.move(seconds: 100, speed: 12, verticalSpeed: -1.5)
        let analysis = TrackAnalyzer.analyze(builder.points)

        XCTAssertEqual(analysis.runCount, 1)
    }

    func testShortRollerDoesNotCountAsARun() {
        var builder = TrackBuilder()
        builder.move(seconds: 400, speed: 4, verticalSpeed: 0.75)
        builder.move(seconds: 10, speed: 6, verticalSpeed: -1.5)  // 15 m seulement
        builder.move(seconds: 60, speed: 0, verticalSpeed: 0)
        let analysis = TrackAnalyzer.analyze(builder.points)

        XCTAssertEqual(analysis.runCount, 0)
    }

    func testTrimsStopsAtTheTopAndBottom() {
        var builder = TrackBuilder()
        builder.lap()
        builder.move(seconds: 120, speed: 0, verticalSpeed: 0) // pause en bas
        let analysis = TrackAnalyzer.analyze(builder.points)
        let run = try! XCTUnwrap(analysis.runs.first)

        XCTAssertGreaterThan(analysis.speeds[run.startIndex], 1)
        XCTAssertGreaterThan(analysis.speeds[run.endIndex], 1)
    }

    func testLiveDetectionCountsRunInProgress() {
        var builder = TrackBuilder()
        builder.lap()
        builder.move(seconds: 400, speed: 4, verticalSpeed: 0.75)
        builder.move(seconds: 60, speed: 12, verticalSpeed: -1.5) // 90 m descendus pour l'instant
        let analysis = TrackAnalyzer.analyze(builder.points)

        XCTAssertEqual(analysis.runCount, 2)
        XCTAssertEqual(analysis.currentDirection, .descending)
    }

    func testEmptyTrack() {
        let analysis = TrackAnalyzer.analyze([])
        XCTAssertEqual(analysis.runCount, 0)
        XCTAssertEqual(analysis.maxSpeed, 0)
    }
}

final class TrackMergerTests: XCTestCase {
    func testFillsGapsFromSecondaryTrackWithAltitudeOffset() {
        var phone = TrackBuilder()
        for _ in 0..<2 { phone.lap() }

        var watch = TrackBuilder(altitude: 1530) // le GPS de la montre lit 30 m de plus
        watch.source = .watch
        for _ in 0..<2 { watch.lap() }

        // L'iPhone a perdu le signal pendant la deuxième descente.
        let lost = phone.points.count - 150 ..< phone.points.count - 20
        let phonePoints = phone.points.enumerated().filter { !lost.contains($0.offset) }.map(\.element)

        let merged = TrackMerger.merge(primary: phonePoints, secondary: watch.points)

        XCTAssertGreaterThan(merged.count, phonePoints.count)
        XCTAssertTrue(merged.contains { $0.source == .watch })
        XCTAssertEqual(zip(merged, merged.dropFirst()).allSatisfy { $0.timestamp <= $1.timestamp }, true)

        let watchPoint = try! XCTUnwrap(merged.first { $0.source == .watch })
        let original = try! XCTUnwrap(phone.points.first { $0.timestamp == watchPoint.timestamp })
        XCTAssertEqual(watchPoint.altitude, original.altitude, accuracy: 6)

        let analysis = TrackAnalyzer.analyze(merged)
        XCTAssertEqual(analysis.runCount, 2)
    }

    func testSameOuting() {
        let t = Date(timeIntervalSince1970: 0)
        let day = t...t.addingTimeInterval(6 * 3600)
        let morning = t.addingTimeInterval(600)...t.addingTimeInterval(3 * 3600)
        let nextDay = t.addingTimeInterval(86_400)...t.addingTimeInterval(90_000)
        XCTAssertTrue(TrackMerger.isSameOuting(day, morning))
        XCTAssertFalse(TrackMerger.isSameOuting(day, nextDay))
    }

    func testCodingRoundTrip() {
        var builder = TrackBuilder()
        builder.move(seconds: 5, speed: 10, verticalSpeed: -1)
        let decoded = TrackCoding.decode(TrackCoding.encode(builder.points))
        XCTAssertEqual(decoded, builder.points)
    }
}

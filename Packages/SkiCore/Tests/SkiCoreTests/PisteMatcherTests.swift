import XCTest
@testable import SkiCore

final class PisteMatcherTests: XCTestCase {
    /// Deux pistes bout à bout le long du méridien 6,0 : A (km 0–1,1) puis B (km 1,1–2,2),
    /// et une piste C parallèle à A, 300 m à l'est.
    private func resort(closedB: Bool = false) -> ResortMap {
        func path(lon: Double, from: Double, to: Double) -> [Coordinate] {
            stride(from: from, through: to, by: 0.0005).map { Coordinate(latitude: $0, longitude: lon) }
        }
        let lonShift = 300 / (cos(45.0 * .pi / 180) * 111_320)
        return ResortMap(
            id: "test", name: "Test", region: "", center: Coordinate(latitude: 45.01, longitude: 6.0),
            cameraDistance: 3000, attribution: "",
            pistes: [
                Piste(id: 1, name: "Alpha", ref: nil, difficulty: .easy, isClosed: false, path: path(lon: 6.0, from: 45.0, to: 45.01)),
                Piste(id: 2, name: "Bravo", ref: nil, difficulty: .intermediate, isClosed: closedB, path: path(lon: 6.0, from: 45.01, to: 45.02)),
                Piste(id: 3, name: "Charlie", ref: nil, difficulty: .advanced, isClosed: false, path: path(lon: 6.0 + lonShift, from: 45.0, to: 45.01)),
            ],
            lifts: []
        )
    }

    /// Une descente qui part de `latitude` et roule `seconds` secondes vers le nord.
    private func analysis(from latitude: Double, longitude: Double = 6.0, seconds: Int, offsetMeters: Double = 0) -> TrackAnalysis {
        var builder = TrackBuilder()
        builder.move(seconds: 400, speed: 4, verticalSpeed: 0.75)
        builder.latitude = latitude
        builder.longitude = longitude + offsetMeters / (cos(45.0 * .pi / 180) * 111_320)
        builder.move(seconds: seconds, speed: 12, verticalSpeed: -1.5)
        return TrackAnalyzer.analyze(builder.points)
    }

    func testSinglePiste() throws {
        let analysis = analysis(from: 45.0, seconds: 80) // 960 m, tout sur Alpha
        let match = try XCTUnwrap(PisteMatcher(resort: resort()).matches(for: analysis)[1])
        XCTAssertEqual(match.title, "Alpha")
        XCTAssertEqual(match.level, .green)
        XCTAssertGreaterThan(match.coverage, 0.95)
    }

    func testChangingPisteMidRun() throws {
        let analysis = analysis(from: 45.0, seconds: 160) // 1 920 m : Alpha puis Bravo
        let match = try XCTUnwrap(PisteMatcher(resort: resort()).matches(for: analysis)[1])
        XCTAssertEqual(match.segments.map(\.name), ["Alpha", "Bravo"])
        XCTAssertEqual(match.title, "Alpha puis Bravo")
        XCTAssertEqual(match.segments[0].distance, 1_100, accuracy: 150)
        XCTAssertGreaterThan(match.segments[0].verticalDrop, 100)
    }

    func testParallelPisteIsNotConfused() throws {
        // On skie 300 m à l'est : c'est Charlie, pas Alpha.
        let analysis = analysis(from: 45.0, seconds: 80, offsetMeters: 300)
        let match = try XCTUnwrap(PisteMatcher(resort: resort()).matches(for: analysis)[1])
        XCTAssertEqual(match.title, "Charlie")
    }

    func testGPSNoiseDoesNotSplitARun() throws {
        // 15 m d'écart latéral entre Alpha et le GPS : toujours Alpha, une seule portion.
        let analysis = analysis(from: 45.0, seconds: 80, offsetMeters: 15)
        let match = try XCTUnwrap(PisteMatcher(resort: resort()).matches(for: analysis)[1])
        XCTAssertEqual(match.segments.count, 1)
        XCTAssertEqual(match.title, "Alpha")
    }

    func testOffPisteGetsNoName() {
        let analysis = analysis(from: 45.0, seconds: 80, offsetMeters: 1_000)
        XCTAssertNil(PisteMatcher(resort: resort()).matches(for: analysis)[1])
    }

    func testClosedPisteIsNeverMatched() {
        let analysis = analysis(from: 45.011, seconds: 60) // sur Bravo, fermée
        XCTAssertNil(PisteMatcher(resort: resort(closedB: true)).matches(for: analysis)[1])
    }

    func testStatistics() throws {
        let matcher = PisteMatcher(resort: resort())
        let a = try XCTUnwrap(matcher.matches(for: analysis(from: 45.0, seconds: 80))[1])
        let b = try XCTUnwrap(matcher.matches(for: analysis(from: 45.0, seconds: 160))[1])
        let c = try XCTUnwrap(matcher.matches(for: analysis(from: 45.0, seconds: 80, offsetMeters: 300))[1])

        let stats = PisteStatistics(matches: [a, b, c])
        XCTAssertEqual(stats.mostDescended?.name, "Alpha")
        XCTAssertEqual(stats.mostDescended?.runs, 2)
        XCTAssertEqual(stats.pistes.first { $0.name == "Bravo" }?.runs, 1)
        XCTAssertEqual(stats.fastest?.maxSpeed ?? 0, 12, accuracy: 0.5)
    }

    func testBromontIsFoundFromItsCenter() {
        XCTAssertEqual(ResortCatalog.resort(near: Coordinate(latitude: 45.29, longitude: -72.64))?.id, "bromont")
        XCTAssertNil(ResortCatalog.resort(near: Coordinate(latitude: 46.8, longitude: -71.2)))
    }
}

final class BromontMatchingTests: XCTestCase {
    /// Un skieur qui suit exactement le tracé d'une piste, avec ~8 m de bruit GPS.
    private func skier(on piste: Piste, seed: UInt64) -> TrackAnalysis {
        var builder = TrackBuilder()
        builder.move(seconds: 400, speed: 4, verticalSpeed: 0.75)
        let totalLength = piste.length
        let speed = 10.0
        let seconds = max(10, Int(totalLength / speed))
        let drop = max(60.0, totalLength * 0.15)

        // Interpolation le long de la piste.
        var cumulative: [Double] = [0]
        for (a, b) in zip(piste.path, piste.path.dropFirst()) {
            cumulative.append(cumulative.last! + Geo.distance(lat1: a.latitude, lon1: a.longitude, lat2: b.latitude, lon2: b.longitude))
        }
        var points: [TrackPoint] = []
        var s = seed
        func noise() -> Double {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            return (Double(s >> 11) / Double(1 << 53) * 2 - 1) * 8 / 111_320
        }
        var segment = 0
        for t in 0..<seconds {
            let distance = totalLength * Double(t) / Double(seconds - 1)
            while segment < cumulative.count - 2, cumulative[segment + 1] < distance { segment += 1 }
            let span = max(0.001, cumulative[segment + 1] - cumulative[segment])
            let f = min(1, max(0, (distance - cumulative[segment]) / span))
            let a = piste.path[segment], b = piste.path[segment + 1]
            points.append(TrackPoint(
                timestamp: builder.time.addingTimeInterval(Double(t + 1)),
                latitude: a.latitude + (b.latitude - a.latitude) * f + noise(),
                longitude: a.longitude + (b.longitude - a.longitude) * f + noise(),
                altitude: builder.altitude - drop * Double(t) / Double(seconds),
                speed: speed,
                horizontalAccuracy: 5
            ))
        }
        return TrackAnalyzer.analyze(builder.points + points)
    }

    func testRecoversTheNameOfRealPistesInEveryResort() throws {
        XCTAssertGreaterThanOrEqual(ResortCatalog.all.count, 3)
        for resort in ResortCatalog.all {
            let matcher = PisteMatcher(resort: resort)
            var tried = 0, mentioned = 0
            var wrong: [String] = []
            for group in resort.pisteGroups where !group.isClosed && group.pistes.contains(where: { $0.name != nil }) {
                let piste = group.labelPiste
                guard piste.length > 250 else { continue }
                tried += 1
                let analysis = skier(on: piste, seed: UInt64(piste.id))
                guard let match = matcher.matches(for: analysis).values.first else {
                    wrong.append("\(group.name) → aucune")
                    continue
                }
                if match.segments.contains(where: { $0.name == group.name }) { mentioned += 1 } else { wrong.append("\(group.name) → \(match.title)") }
            }
            print("\(resort.name): \(tried) pistes essayées, \(mentioned) retrouvées. Ratées : \(wrong)")
            XCTAssertGreaterThan(tried, 8, resort.name)
            XCTAssertGreaterThanOrEqual(Double(mentioned) / Double(max(tried, 1)), 0.75, resort.name)
        }
    }
}

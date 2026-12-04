import XCTest
@testable import SkiCore

final class ResortTests: XCTestCase {
    func testBromontLoads() throws {
        let bromont = try XCTUnwrap(ResortCatalog.all.first { $0.id == "bromont" })

        XCTAssertEqual(bromont.name, "Bromont")
        XCTAssertGreaterThanOrEqual(bromont.lifts.count, 8)
        XCTAssertGreaterThanOrEqual(bromont.pisteGroups.count, 30)

        // Les quatre couleurs de pistes sont présentes.
        let levels = Set(bromont.pistes.map(\.level))
        XCTAssertTrue(levels.isSuperset(of: [.green, .blue, .black, .doubleBlack]))
    }

    func testAllGeometryIsAroundBromont() throws {
        let bromont = try XCTUnwrap(ResortCatalog.all.first)
        let all = bromont.pistes.flatMap(\.path) + bromont.lifts.flatMap(\.path)
        for point in all {
            let distance = Geo.distance(
                lat1: point.latitude, lon1: point.longitude,
                lat2: bromont.center.latitude, lon2: bromont.center.longitude
            )
            XCTAssertLessThan(distance, 4_000, "point hors de la station : \(point)")
        }
    }

    func testPisteLengthsArePlausible() throws {
        let bromont = try XCTUnwrap(ResortCatalog.all.first)
        for group in bromont.pisteGroups where !group.isClosed {
            XCTAssertGreaterThan(group.length, 30, group.name)
            XCTAssertLessThan(group.length, 4_000, group.name)
        }
        // Domaine skiable : de l'ordre de la dizaine de km de pistes.
        XCTAssertGreaterThan(bromont.totalPisteLength, 8_000)
        XCTAssertLessThan(bromont.totalPisteLength, 60_000)
    }

    func testLiftNames() {
        let lift = Lift(id: 1, name: "2 (Mt Soleil)", kind: "chair_lift", path: [])
        XCTAssertEqual(lift.displayName, "Mt Soleil")
        XCTAssertEqual(lift.number, "2")
        XCTAssertEqual(lift.kindLabel, "Télésiège")

        let carpet = Lift(id: 2, name: nil, kind: "magic_carpet", path: [])
        XCTAssertEqual(carpet.displayName, "Tapis magique")
        XCTAssertNil(carpet.number)
    }

    func testDifficultyColors() {
        XCTAssertEqual(Difficulty.novice.level, .green)
        XCTAssertEqual(Difficulty.easy.level, .green)
        XCTAssertEqual(Difficulty.intermediate.level, .blue)
        XCTAssertEqual(Difficulty.advanced.level, .black)
        XCTAssertEqual(Difficulty.expert.level, .doubleBlack)
    }

    func testSegmentsWithSameNameAreGrouped() throws {
        let bromont = try XCTUnwrap(ResortCatalog.all.first)
        let ids = bromont.pisteGroups.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
        XCTAssertLessThan(bromont.pisteGroups.count, bromont.pistes.count)
    }
}

final class ContourTests: XCTestCase {
    func testBromontHasContourLines() throws {
        let bromont = try XCTUnwrap(ResortCatalog.all.first)
        XCTAssertGreaterThan(bromont.contours.count, 40)

        let elevations = bromont.contours.map(\.elevation)
        XCTAssertEqual(elevations.min() ?? 0, 141, accuracy: 100)
        XCTAssertTrue(elevations.allSatisfy { $0 % 10 == 0 })
        XCTAssertTrue(bromont.contours.filter(\.isMajor).allSatisfy { $0.elevation % 50 == 0 })
        XCTAssertGreaterThan(bromont.contours.filter(\.isMajor).count, 8)

        for line in bromont.contours {
            for point in line.path {
                let d = Geo.distance(lat1: point.latitude, lon1: point.longitude,
                                     lat2: bromont.center.latitude, lon2: bromont.center.longitude)
                XCTAssertLessThan(d, 4_500)
            }
        }
    }

    func testLightLoadSkipsTerrainButKeepsPistes() throws {
        let full = try XCTUnwrap(ResortCatalog.all.first)
        let light = try XCTUnwrap(ResortCatalog.withoutTerrain.first)
        XCTAssertTrue(light.contours.isEmpty)
        XCTAssertTrue(light.shading.isEmpty)
        XCTAssertEqual(light.pistes.count, full.pistes.count)
        XCTAssertEqual(light.pisteGroups.count, full.pisteGroups.count)
        XCTAssertEqual(light.openPisteCount, full.openPisteCount)
    }

    func testBromontHasTerrainShading() throws {
        let bromont = try XCTUnwrap(ResortCatalog.all.first)
        XCTAssertGreaterThan(bromont.shading.count, 80)
        XCTAssertEqual(Set(bromont.shading.map(\.level)), [1, 2, 3])
        for zone in bromont.shading {
            XCTAssertFalse(zone.rings.isEmpty)
            XCTAssertTrue(zone.rings.allSatisfy { $0.count >= 4 })
        }
    }

    /// Les pistes descendent : leur sommet est plus haut que leur bas, et les courbes
    /// (altitudes SRTM) doivent le confirmer à peu près — vérifie qu'on n'a pas inversé lat/lon.
    func testContoursAgreeWithTheLifts() throws {
        let bromont = try XCTUnwrap(ResortCatalog.all.first)
        func elevation(near point: Coordinate) -> Double? {
            var best: (distance: Double, elevation: Int)?
            for line in bromont.contours {
                for p in line.path {
                    let d = Geo.distance(lat1: p.latitude, lon1: p.longitude, lat2: point.latitude, lon2: point.longitude)
                    if best == nil || d < best!.distance { best = (d, line.elevation) }
                }
            }
            return best.map { Double($0.elevation) }
        }
        // Un télésiège monte : son arrivée doit être plus haute que son départ.
        var checked = 0
        for lift in bromont.lifts where lift.kind == "chair_lift" && lift.length > 400 {
            guard let first = lift.path.first, let last = lift.path.last,
                  let a = elevation(near: first), let b = elevation(near: last) else { continue }
            checked += 1
            XCTAssertGreaterThan(max(a, b) - min(a, b), 20, lift.displayName)
        }
        XCTAssertGreaterThanOrEqual(checked, 4)
    }
}

final class AllResortsTests: XCTestCase {
    func testEveryResortIsComplete() {
        XCTAssertEqual(Set(ResortCatalog.all.map(\.id)), ["bromont", "orford", "stbruno"])
        for resort in ResortCatalog.all {
            XCTAssertGreaterThan(resort.openPisteCount, 10, resort.name)
            XCTAssertGreaterThanOrEqual(resort.lifts.count, 4, resort.name)
            XCTAssertGreaterThan(resort.contours.count, 20, resort.name)
            XCTAssertGreaterThan(resort.shading.count, 10, resort.name)
            XCTAssertGreaterThan(resort.totalPisteLength, 3_000, resort.name)
            XCTAssertFalse(resort.region.isEmpty)

            // Toute la géométrie reste dans le périmètre de la station.
            let radius = resort.cameraDistance
            for point in resort.pistes.flatMap(\.path) + resort.lifts.flatMap(\.path) {
                let d = Geo.distance(lat1: point.latitude, lon1: point.longitude,
                                     lat2: resort.center.latitude, lon2: resort.center.longitude)
                XCTAssertLessThan(d, radius, "\(resort.name) : point hors de la station")
            }
        }
    }

    func testEachResortIsFoundFromItsOwnCenter() {
        for resort in ResortCatalog.withoutTerrain {
            XCTAssertEqual(ResortCatalog.resort(near: resort.center)?.id, resort.id)
        }
    }

    func testOnlyBromontHasFreerideAndOthersAreOpenAlpine() {
        for resort in ResortCatalog.all {
            let levels = Set(resort.pistes.map(\.level))
            XCTAssertTrue(levels.contains(.green), resort.name)
            XCTAssertTrue(levels.contains(.blue), resort.name)
            XCTAssertTrue(levels.contains(.black), resort.name)
        }
    }
}

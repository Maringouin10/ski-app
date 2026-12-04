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

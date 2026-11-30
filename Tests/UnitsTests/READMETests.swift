import Units
import XCTest

/// Mirrors every code sample in README.md's "Substances and Inventory" section, so the
/// documented output cannot drift from the implementation.
final class READMETests: XCTestCase {
    private func orchard() throws -> SubstanceRegistry {
        try SubstanceRegistryBuilder()
            .define("apple", countable: true, measures: ["carton": 48], bridges: ["150 g/apple"])
            .define("person", countable: true)
            .define("flour", measures: ["sack": 25_000], bridges: ["1 g/flour"])
            .registry()
    }

    func testSeparation() throws {
        let substances = try orchard()
        let apple = try substances.require("apple")
        let person = try substances.require("person")

        XCTAssertThrowsError(try apple.measure(288) + person.measure(4))
    }

    func testMeasures() throws {
        let substances = try orchard()
        let apple = try substances.require("apple")
        let harvest = apple.measure(288)

        let carton = apple.unit("carton")!
        XCTAssertEqual(carton.symbol, "apple.carton")
        XCTAssertEqual(try harvest.convert(to: carton).description, "6.0 apple.carton")

        let loose = apple.measure(96)
        let packed = apple.measure(2, in: "carton")!
        XCTAssertEqual(try (loose + packed).description, "192.0 apple")
    }

    func testBridges() throws {
        let substances = try orchard()
        let apple = try substances.require("apple")
        XCTAssertEqual(try apple.measure(288).convert(to: .kilogram, via: substances).description, "43.2 kg")
    }

    func testMolarMass() throws {
        let chemicals = try SubstanceRegistryBuilder()
            .define("water", bridges: ["18.015 g/water", "1 mol/water"])
            .registry()
        let water = try chemicals.require("water")
        XCTAssertEqual(try water.measure(2).convert(to: .gram, via: chemicals).description, "36.03 g")
    }

    func testBridgeChain() throws {
        let bakery = try SubstanceRegistryBuilder()
            .define("apple", bridges: ["150 g/apple"])
            .define("pie", bridges: ["6 apple/pie"])
            .registry()
        let pie = try bakery.require("pie")
        XCTAssertEqual(try pie.measure(2).convert(to: .gram, via: bakery).description, "1800.0 g")
    }

    func testCounting() throws {
        let substances = try orchard()
        let apple = try substances.require("apple")

        XCTAssertEqual(try 2.measured(in: .dozen).convert(to: .each).description, "24.0 ea")
        XCTAssertThrowsError(try 1.measured(in: .dozen) + 1.measured(in: .mole))

        let cartons = apple.measure(2, in: "carton")!
        XCTAssertEqual(try cartons.convert(to: .each, via: substances).description, "96.0 ea")
        XCTAssertThrowsError(try 96.measured(in: .each).convert(to: .gram, via: substances))
    }

    func testManifestSample() throws {
        let data = Data("""
        {
          "substances": [
            { "id": "apple", "name": "Granny Smith", "countable": true,
              "measures": { "carton": 48 }, "bridges": ["150 g/apple"] },
            { "id": "flour", "measures": { "sack": 25000 }, "bridges": ["1 g/flour"] }
          ]
        }
        """.utf8)
        let manifest = try JSONDecoder().decode(SubstanceManifest.self, from: data)
        let substances = try SubstanceRegistryBuilder().add(manifest).registry()
        XCTAssertEqual(substances.allSubstances.map(\.id), ["apple", "flour"])
    }

    func testInventorySample() throws {
        let substances = try orchard()
        let apple = try substances.require("apple")

        var stock = Inventory()
        try stock.add(apple.measure(96))
        try stock.add(apple.measure(2, in: "carton")!)
        XCTAssertEqual(stock[apple]!.description, "192.0 apple")
        XCTAssertEqual(stock.count, 1)

        XCTAssertThrowsError(try stock.remove(apple.measure(500)))
        try stock.remove(apple.measure(500), allowingNegative: true)
        XCTAssertEqual(stock[apple]!.description, "-308.0 apple")
    }

    func testInventoryTotals() throws {
        let substances = try orchard()
        let apple = try substances.require("apple")
        let flour = try substances.require("flour")

        let pantry = try Inventory([apple.measure(10), flour.measure(500)])
        XCTAssertEqual(try pantry.total(in: .gram, via: substances).description, "2000.0 g")

        // Flour is continuous, so the pantry cannot be totalled as a count.
        XCTAssertThrowsError(try pantry.total(in: .each, via: substances))
    }

    func testInventoryDecodingSample() throws {
        let substances = try orchard()
        let apple = try substances.require("apple")
        let data = try JSONEncoder().encode(try Inventory([apple.measure(10)]))

        let decoder = JSONDecoder()
        decoder.userInfo[Unit.registryUserInfoKey] = substances.units
        let restored = try decoder.decode(Inventory.self, from: data)
        XCTAssertEqual(restored[apple]?.value, 10)
    }

    func testCompositeUnitSample() throws {
        let substances = try orchard()
        let apple = try substances.require("apple")
        let person = try substances.require("person")

        let pickRate = 600.measured(in: apple.base / .day / person.base)
        let weekly = try (person.measure(4) * pickRate)
            .convert(to: apple.unit("carton")! / .week)
        XCTAssertEqual(weekly.description, "350.0 apple.carton/week")
    }
}

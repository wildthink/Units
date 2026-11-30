import Units
import XCTest

final class SubstanceTests: XCTestCase {
    /// An orchard registry: apples by the carton, oranges by the crate, and people.
    private func orchard() throws -> SubstanceRegistry {
        try SubstanceRegistryBuilder()
            .define("apple", name: "Granny Smith", countable: true,
                    measures: ["carton": 48, "bushel": 125],
                    bridges: ["150 g/apple"])
            .define("orange", countable: true, measures: ["crate": 30])
            .define("person", countable: true)
            .define("flour", measures: ["sack": 25_000])
            .registry()
    }

    // MARK: Minting

    func testBaseUnitIsTheIdentifier() throws {
        let apple = try orchard().require("apple")
        XCTAssertEqual(apple.id, "apple")
        XCTAssertEqual(apple.name, "Granny Smith")
        XCTAssertEqual(apple.base.symbol, "apple")
        XCTAssertEqual(apple.dimension, .substance("apple"))
        XCTAssertEqual(apple.base.dimension, [.substance("apple"): 1])
    }

    func testDerivedMeasuresAreNamespacedBySubstance() throws {
        let substances = try orchard()
        let apple = try substances.require("apple")
        let orange = try substances.require("orange")

        XCTAssertEqual(apple.unit("carton")?.symbol, "apple.carton")
        XCTAssertEqual(orange.unit("crate")?.symbol, "orange.crate")
        // A measure name is scoped to its substance, so there is no global "carton".
        XCTAssertNil(orange.unit("carton"))
        XCTAssertEqual(Set(apple.measures.keys), ["carton", "bushel"])
    }

    func testSubstanceIDRoundTripsThroughTheDimension() {
        XCTAssertEqual(Quantity.substance("apple").substanceID, "apple")
        XCTAssertNil(Quantity.mass.substanceID)
        XCTAssertNil(Quantity.count.substanceID)
    }

    // MARK: Separation — the point of the whole design

    func testDifferentSubstancesCannotBeAdded() throws {
        let substances = try orchard()
        let apples = try substances.measure(288, of: "apple")
        let people = try substances.measure(4, of: "person")

        XCTAssertThrowsError(try apples + people) { error in
            guard case UnitError.incompatibleUnits = error else {
                return XCTFail("expected incompatibleUnits, got \(error)")
            }
        }
        XCTAssertFalse(apples.isDimensionallyEquivalent(to: people))
    }

    func testDifferentSubstancesDoNotCancel() throws {
        let substances = try orchard()
        let apples = try substances.measure(10, of: "apple")
        let people = try substances.measure(2, of: "person")

        // Dividing one substance by another leaves *both* dimensions standing, rather than
        // collapsing to a dimensionless 5 the way a shared `.amount` dimension would.
        let perPerson = apples / people
        XCTAssertEqual(perPerson.value, 5, accuracy: 1e-9)
        XCTAssertEqual(perPerson.unit.dimension, [.substance("apple"): 1, .substance("person"): -1])
    }

    func testSameSubstanceAddsAcrossItsOwnMeasures() throws {
        let substances = try orchard()
        let apple = try substances.require("apple")
        let loose = apple.measure(96)
        let carton = try XCTUnwrap(apple.measure(2, in: "carton"))

        let total = try loose + carton
        XCTAssertEqual(total.value, 192, accuracy: 1e-9) // 96 + 2*48
        XCTAssertEqual(total.unit.symbol, "apple")
    }

    func testIntraSubstanceConversion() throws {
        let apple = try orchard().require("apple")
        let harvest = apple.measure(288)

        let cartons = try harvest.convert(to: XCTUnwrap(apple.unit("carton")))
        XCTAssertEqual(cartons.value, 6, accuracy: 1e-9)
        XCTAssertEqual(cartons.unit.symbol, "apple.carton")
    }

    // MARK: Bridges

    func testBridgeIsStoredAsARatePerSubstance() throws {
        let apple = try orchard().require("apple")
        // Declared "150 g/apple", plus the auto-minted count bridge for a countable substance.
        XCTAssertEqual(apple.bridges.count, 2)

        let mass = try XCTUnwrap(apple.bridges.first { $0.unit.dimension[.mass] == 1 })
        XCTAssertEqual(mass.value, 150, accuracy: 1e-9)
        XCTAssertEqual(mass.unit.dimension[.substance("apple")], -1)
    }

    func testBridgeAppliedByMultiplicationCancelsTheSubstance() throws {
        let apple = try orchard().require("apple")
        let mass = try XCTUnwrap(apple.bridges.first { $0.unit.dimension[.mass] == 1 })

        let weight = apple.measure(288) * mass
        XCTAssertEqual(weight.value, 43200, accuracy: 1e-6)
        XCTAssertEqual(weight.unit.dimension, [.mass: 1])
    }

    func testCountableSubstanceGetsAnEachBridge() throws {
        let substances = try orchard()
        let person = try substances.require("person")
        XCTAssertTrue(person.isCountable)

        let bridge = try XCTUnwrap(person.bridges.first)
        XCTAssertEqual(bridge.unit.dimension[.count], 1)
        XCTAssertEqual(bridge.unit.dimension[.substance("person")], -1)

        let headcount = person.measure(4) * bridge
        XCTAssertEqual(headcount.value, 4, accuracy: 1e-9)
        XCTAssertEqual(headcount.unit.dimension, [.count: 1])
    }

    func testContinuousSubstanceGetsNoCountBridge() throws {
        let flour = try orchard().require("flour")
        XCTAssertFalse(flour.isCountable)
        XCTAssertTrue(flour.bridges.isEmpty)
    }

    func testBridgeWrittenInvertedIsNormalized() throws {
        // "1 apple/150g" is the same statement upside down; it should be inverted, not rejected.
        let substances = try SubstanceRegistryBuilder()
            .define("widget", bridges: ["0.004 widget/g"])
            .registry()
        let bridge = try XCTUnwrap(substances.require("widget").bridges.first)

        XCTAssertEqual(bridge.unit.dimension[.substance("widget")], -1)
        XCTAssertEqual(bridge.value, 250, accuracy: 1e-9) // 1/0.004
    }

    func testMolarMassIsJustABridge() throws {
        // Nothing about bridges is inventory-specific: molar mass is the same mechanism.
        // A bridge must name its own substance, so one unit of `water` is one mole of it,
        // and the two bridges carry molar mass and the link to `mol`.
        let substances = try SubstanceRegistryBuilder()
            .define("water", bridges: ["18.015 g/water", "1 mol/water"])
            .registry()
        let water = try substances.require("water")
        let molarMass = try XCTUnwrap(water.bridges.first { $0.unit.dimension[.mass] == 1 })
        let perMole = try XCTUnwrap(water.bridges.first { $0.unit.dimension[.amountOfSubstance] == 1 })

        let grams = water.measure(2) * molarMass
        XCTAssertEqual(grams.value, 36.03, accuracy: 1e-9)
        XCTAssertEqual(grams.unit.dimension, [.mass: 1])

        let moles = water.measure(2) * perMole
        XCTAssertEqual(moles.value, 2, accuracy: 1e-9)
        XCTAssertEqual(moles.unit.dimension, [.amountOfSubstance: 1])
    }

    // MARK: Ownership

    func testSubstanceOfMeasurement() throws {
        let substances = try orchard()
        let apples = try substances.measure(5, of: "apple")
        XCTAssertEqual(substances.substance(of: apples)?.id, "apple")

        // A mixed unit has no single owner.
        let people = try substances.measure(2, of: "person")
        XCTAssertNil(substances.substance(of: apples / people))

        // Nor does a plain physical measurement.
        XCTAssertNil(substances.substance(of: Measurement(value: 1, unit: .kilogram)))
    }

    // MARK: Errors

    func testDuplicateSubstanceThrows() throws {
        let builder = try SubstanceRegistryBuilder().define("apple")
        XCTAssertThrowsError(try builder.define("apple")) { error in
            XCTAssertEqual(error as? SubstanceError, .duplicateSubstance(id: "apple"))
        }
    }

    func testUnknownSubstanceThrows() throws {
        let substances = try orchard()
        XCTAssertNil(substances.substance("pear"))
        XCTAssertThrowsError(try substances.require("pear")) { error in
            XCTAssertEqual(error as? SubstanceError, .unknownSubstance(id: "pear"))
        }
    }

    func testBridgeNotMentioningItsSubstanceThrows() throws {
        let builder = try SubstanceRegistryBuilder().define("apple", bridges: ["150 g/mol"])
        XCTAssertThrowsError(try builder.registry()) { error in
            guard case let .malformedBridge(substance, _, _)? = error as? SubstanceError else {
                return XCTFail("expected malformedBridge, got \(error)")
            }
            XCTAssertEqual(substance, "apple")
        }
    }

    func testNonLinearBridgeThrows() throws {
        let builder = try SubstanceRegistryBuilder().define("apple", bridges: ["150 g/apple^2"])
        XCTAssertThrowsError(try builder.registry()) { error in
            guard case .malformedBridge? = error as? SubstanceError else {
                return XCTFail("expected malformedBridge, got \(error)")
            }
        }
    }

    func testUnparsableBridgeThrows() throws {
        let builder = try SubstanceRegistryBuilder().define("apple", bridges: ["not a measurement"])
        XCTAssertThrowsError(try builder.registry()) { error in
            guard case .unparsableBridge? = error as? SubstanceError else {
                return XCTFail("expected unparsableBridge, got \(error)")
            }
        }
    }

    /// A substance identifier that collides with an existing unit symbol must be rejected,
    /// not silently shadow it.
    func testSubstanceCollidingWithABuiltInUnitThrows() throws {
        let builder = try SubstanceRegistryBuilder().define("kg")
        XCTAssertThrowsError(try builder.registry())
    }

    // MARK: Manifest

    func testManifestDecodesAndBuilds() throws {
        let json = Data("""
        {
          "substances": [
            { "id": "apple", "name": "Granny Smith", "countable": true,
              "measures": { "carton": 48 }, "bridges": ["150 g/apple"] },
            { "id": "flour", "measures": { "sack": 25000 } }
          ]
        }
        """.utf8)

        let manifest = try JSONDecoder().decode(SubstanceManifest.self, from: json)
        let substances = try SubstanceRegistryBuilder().add(manifest).registry()

        let apple = try substances.require("apple")
        XCTAssertEqual(apple.name, "Granny Smith")
        XCTAssertTrue(apple.isCountable)
        XCTAssertEqual(apple.unit("carton")?.symbol, "apple.carton")
        XCTAssertEqual(apple.bridges.count, 2)

        let flour = try substances.require("flour")
        XCTAssertEqual(flour.name, "flour") // defaults to id
        XCTAssertFalse(flour.isCountable)
        XCTAssertEqual(substances.allSubstances.map(\.id), ["apple", "flour"])
    }

    func testManifestRoundTrips() throws {
        let manifest = SubstanceManifest(substances: [
            SubstanceSpec(id: "apple", countable: true, measures: ["carton": 48]),
        ])
        let data = try JSONEncoder().encode(manifest)
        XCTAssertEqual(try JSONDecoder().decode(SubstanceManifest.self, from: data), manifest)
    }

    func testBridgeMayReferenceASubstanceDefinedLater() throws {
        // Bridges are parsed in a second pass, so definition order must not matter.
        let substances = try SubstanceRegistryBuilder()
            .define("crate", bridges: ["0.5 apple/crate"])
            .define("apple")
            .registry()
        let crate = try substances.require("crate")
        XCTAssertEqual(crate.bridges.first?.unit.dimension[.substance("apple")], 1)
    }
}

// MARK: - Counting units

final class CountQuantityTests: XCTestCase {
    func testCountUnitsConvert() throws {
        let twoDozen = Measurement(value: 2, unit: .dozen)
        XCTAssertEqual(try twoDozen.convert(to: .each).value, 24, accuracy: 1e-9)
        XCTAssertEqual(try Measurement(value: 1, unit: .gross).convert(to: .dozen).value, 12, accuracy: 1e-9)
        XCTAssertEqual(try Measurement(value: 3, unit: .pair).convert(to: .each).value, 6, accuracy: 1e-9)
    }

    /// Counting is deliberately a separate dimension from chemical amount, so the two
    /// neither convert nor cancel.
    func testCountDoesNotMixWithAmountOfSubstance() throws {
        let dozen = Measurement(value: 1, unit: .dozen)
        let mole = Measurement(value: 1, unit: .mole)

        XCTAssertFalse(dozen.isDimensionallyEquivalent(to: mole))
        XCTAssertThrowsError(try dozen.convert(to: .mole))
        XCTAssertThrowsError(try dozen + mole)
    }

    func testCountParsesFromSymbols() throws {
        XCTAssertEqual(Measurement("12ea"), 12.measured(in: .each))
        XCTAssertEqual(Measurement("3dz"), 3.measured(in: .dozen))
    }
}

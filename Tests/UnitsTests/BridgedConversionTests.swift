import Units
import XCTest

final class BridgedConversionTests: XCTestCase {
    /// A bakery: apples weigh something, a pie takes six of them, flour comes in sacks.
    private func bakery() throws -> SubstanceRegistry {
        try SubstanceRegistryBuilder()
            .define("apple", countable: true,
                    measures: ["carton": 48],
                    bridges: ["150 g/apple"])
            .define("pie", countable: true, bridges: ["6 apple/pie"])
            .define("flour", measures: ["sack": 25_000], bridges: ["1 g/flour"])
            .registry()
    }

    // MARK: Same dimension — no bridge involved

    func testSameDimensionDelegatesToPlainConvert() throws {
        let substances = try bakery()
        let apple = try substances.require("apple")

        let cartons = try apple.measure(288).convert(to: XCTUnwrap(apple.unit("carton")), via: substances)
        XCTAssertEqual(cartons.value, 6, accuracy: 1e-9)
        XCTAssertEqual(cartons.unit.symbol, "apple.carton")
    }

    func testNonSubstanceConversionStillWorks() throws {
        let substances = try bakery()
        let km = try Measurement(value: 5, unit: .kilometer).convert(to: .meter, via: substances)
        XCTAssertEqual(km.value, 5000, accuracy: 1e-9)
    }

    // MARK: One hop

    func testSubstanceToMass() throws {
        let substances = try bakery()
        let apples = try substances.measure(288, of: "apple")

        let weight = try apples.convert(to: .kilogram, via: substances)
        XCTAssertEqual(weight.value, 43.2, accuracy: 1e-9)
        XCTAssertEqual(weight.unit, .kilogram)
    }

    func testMassToSubstance() throws {
        let substances = try bakery()
        let apple = try substances.require("apple")

        let apples = try Measurement(value: 43.2, unit: .kilogram)
            .convert(to: apple.base, via: substances)
        XCTAssertEqual(apples.value, 288, accuracy: 1e-6)
        XCTAssertEqual(apples.unit.symbol, "apple")
    }

    /// The source unit is a *derived* measure, so the bridge's denominator (`apple`) does not
    /// cancel at the unit level — only at the dimension level. The result must still be right.
    func testDerivedMeasureBridgesCorrectly() throws {
        let substances = try bakery()
        let apple = try substances.require("apple")
        let cartons = try XCTUnwrap(apple.measure(2, in: "carton"))

        let weight = try cartons.convert(to: .gram, via: substances)
        XCTAssertEqual(weight.value, 14400, accuracy: 1e-6) // 2 * 48 * 150 g
        XCTAssertEqual(weight.unit, .gram)
    }

    func testBridgeIntoADerivedMeasure() throws {
        let substances = try bakery()
        let apple = try substances.require("apple")

        let cartons = try Measurement(value: 14400, unit: .gram)
            .convert(to: XCTUnwrap(apple.unit("carton")), via: substances)
        XCTAssertEqual(cartons.value, 2, accuracy: 1e-9)
    }

    // MARK: Chains

    func testTwoForwardHops() throws {
        let substances = try bakery()
        let pies = try substances.measure(2, of: "pie")

        // pie -> apple -> g, following two bridges.
        let weight = try pies.convert(to: .gram, via: substances)
        XCTAssertEqual(weight.value, 1800, accuracy: 1e-6) // 2 * 6 * 150 g
    }

    func testTwoHopsInReverse() throws {
        let substances = try bakery()
        let pie = try substances.require("pie")

        // g -> pie requires inverting pie's bridge to arrive at pie, then inverting apple's
        // to clear the apple^-1 that leaves behind.
        let pies = try Measurement(value: 1800, unit: .gram).convert(to: pie.base, via: substances)
        XCTAssertEqual(pies.value, 2, accuracy: 1e-9)
        XCTAssertEqual(pies.unit.symbol, "pie")
    }

    func testSubstanceToSubstance() throws {
        let substances = try bakery()
        let apple = try substances.require("apple")

        let apples = try substances.measure(3, of: "pie").convert(to: apple.base, via: substances)
        XCTAssertEqual(apples.value, 18, accuracy: 1e-9)
    }

    func testRoundTripThroughMass() throws {
        let substances = try bakery()
        let apple = try substances.require("apple")
        let original = apple.measure(17)

        let there = try original.convert(to: .ounce, via: substances)
        let back = try there.convert(to: apple.base, via: substances)
        XCTAssertEqual(back.value, 17, accuracy: 1e-9)
    }

    // MARK: Counting

    func testCountableSubstanceConvertsToACount() throws {
        let substances = try bakery()
        let apple = try substances.require("apple")
        let cartons = try XCTUnwrap(apple.measure(2, in: "carton"))

        let count = try substances.count(of: cartons)
        XCTAssertEqual(count.value, 96, accuracy: 1e-9)
        XCTAssertEqual(count.unit, .each)
    }

    func testCountConvertsIntoANamedSubstance() throws {
        let substances = try bakery()
        let apple = try substances.require("apple")

        // Once you have decided the count is apples, `96 ea -> 96 apple` is well defined.
        let apples = try Measurement(value: 96, unit: .each)
            .convert(to: apple.base, via: substances)
        XCTAssertEqual(apples.value, 96, accuracy: 1e-9)
    }

    /// A substance-free count cannot become a mass: `each` does not say each *of what*.
    func testCountAloneCannotBecomeMass() throws {
        let substances = try bakery()
        XCTAssertThrowsError(
            try Measurement(value: 96, unit: .each).convert(to: .gram, via: substances)
        ) { error in
            guard case let .noBridge(from, to)? = error as? SubstanceError else {
                return XCTFail("expected noBridge, got \(error)")
            }
            XCTAssertEqual(from, "ea")
            XCTAssertEqual(to, "g")
        }
    }

    func testContinuousSubstanceHasNoCount() throws {
        let substances = try bakery()
        let flour = try substances.require("flour")
        XCTAssertThrowsError(try substances.count(of: flour.measure(5)))
    }

    // MARK: No path

    func testUnbridgedSubstanceThrows() throws {
        let substances = try SubstanceRegistryBuilder().define("mystery").registry()
        let mystery = try substances.require("mystery")

        XCTAssertThrowsError(try mystery.measure(1).convert(to: .gram, via: substances)) { error in
            XCTAssertEqual(error as? SubstanceError, .noBridge(from: "mystery", to: "g"))
        }
    }

    func testUnreachableDimensionThrows() throws {
        let substances = try bakery()
        let apples = try substances.measure(1, of: "apple")
        // Apples bridge to mass, and mass does not reach seconds.
        XCTAssertThrowsError(try apples.convert(to: .second, via: substances))
    }

    // MARK: Determinism

    func testResultDoesNotDependOnIterationOrder() throws {
        // Dictionary iteration order varies between runs; the search sorts its candidates,
        // so repeated builds of the same definitions must agree.
        var results: Set<Double> = []
        for _ in 0 ..< 25 {
            let substances = try bakery()
            let weight = try substances.measure(2, of: "pie").convert(to: .gram, via: substances)
            results.insert((weight.value * 1e6).rounded())
        }
        XCTAssertEqual(results.count, 1, "bridged conversion returned \(results.count) distinct results")
    }

    // MARK: Guards

    func testZeroRateBridgeIsRejected() throws {
        let builder = try SubstanceRegistryBuilder().define("ghost", bridges: ["0 g/ghost"])
        XCTAssertThrowsError(try builder.registry()) { error in
            guard case let .malformedBridge(_, _, reason)? = error as? SubstanceError else {
                return XCTFail("expected malformedBridge, got \(error)")
            }
            XCTAssertTrue(reason.contains("invertible"), reason)
        }
    }
}

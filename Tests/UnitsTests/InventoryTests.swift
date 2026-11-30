import Units
import XCTest

final class InventoryTests: XCTestCase {
    private var substances: SubstanceRegistry!
    private var apple: Substance!
    private var flour: Substance!
    private var pie: Substance!

    override func setUpWithError() throws {
        substances = try SubstanceRegistryBuilder()
            .define("apple", countable: true, measures: ["carton": 48], bridges: ["150 g/apple"])
            .define("flour", measures: ["sack": 25_000], bridges: ["1 g/flour"])
            .define("pie", countable: true, bridges: ["6 apple/pie"])
            .registry()
        apple = try substances.require("apple")
        flour = try substances.require("flour")
        pie = try substances.require("pie")
    }

    // MARK: Construction

    func testEmptyInventory() {
        let stock = Inventory()
        XCTAssertTrue(stock.isEmpty)
        XCTAssertEqual(stock.count, 0)
        XCTAssertEqual(stock.holdings, [])
        XCTAssertEqual(stock.description, "[]")
    }

    /// The previous implementation could not be constructed from outside the module at all:
    /// `private(set)` on its stored array made the memberwise initializer internal.
    func testInitFromHoldings() throws {
        let stock = try Inventory([apple.measure(12), flour.measure(2500)])
        XCTAssertEqual(stock.count, 2)
        XCTAssertEqual(stock[apple]?.value, 12)
        XCTAssertEqual(stock[flour]?.value, 2500)
        XCTAssertEqual(stock["apple"]?.value, 12)
        XCTAssertEqual(stock.substanceIDs, ["apple", "flour"])
    }

    func testInitMergesRepeatedSubstances() throws {
        let stock = try Inventory([apple.measure(10), apple.measure(5)])
        XCTAssertEqual(stock.count, 1)
        XCTAssertEqual(stock[apple]?.value, 15)
    }

    // MARK: Adding

    func testAddMergesBySubstance() throws {
        var stock = Inventory()
        try stock.add(apple.measure(96))
        try stock.add(flour.measure(1000))
        XCTAssertEqual(stock.count, 2)

        try stock.add(apple.measure(4))
        XCTAssertEqual(stock.count, 2, "adding the same substance must merge, not append")
        XCTAssertEqual(stock[apple]?.value, 100)
    }

    /// Two measures of one substance share its dimension, so a merge converts rather than fails.
    func testAddConvertsAcrossMeasuresOfTheSameSubstance() throws {
        var stock = Inventory()
        try stock.add(apple.measure(96))
        try stock.add(XCTUnwrap(apple.measure(2, in: "carton")))

        XCTAssertEqual(stock.count, 1)
        XCTAssertEqual(stock[apple]?.value, 192) // 96 + 2*48, in the holding's unit
        XCTAssertEqual(stock[apple]?.unit.symbol, "apple")
    }

    /// The non-mutating form previously mutated a copy and then returned `self`, so it was a
    /// silent no-op.
    func testAddingReturnsTheUpdatedInventory() throws {
        let stock = try Inventory([apple.measure(10)])
        let more = try stock.adding(apple.measure(5))

        XCTAssertEqual(more[apple]?.value, 15, "adding() must return the updated copy")
        XCTAssertEqual(stock[apple]?.value, 10, "the original must be untouched")
    }

    func testDifferentSubstancesNeverMerge() throws {
        var stock = Inventory()
        try stock.add(apple.measure(5))
        try stock.add(pie.measure(5))

        XCTAssertEqual(stock.count, 2)
        XCTAssertEqual(stock[apple]?.value, 5)
        XCTAssertEqual(stock[pie]?.value, 5)
    }

    func testAddingANonSubstanceThrows() throws {
        var stock = Inventory()
        XCTAssertThrowsError(try stock.add(Measurement(value: 5, unit: .kilogram))) { error in
            XCTAssertEqual(error as? InventoryError, .notASubstance(unit: "kg"))
        }
        // A rate is not a quantity *of* a substance either.
        XCTAssertThrowsError(try stock.add(apple.measure(5) / pie.measure(1)))
    }

    // MARK: Removing

    func testRemove() throws {
        var stock = try Inventory([apple.measure(100)])
        try stock.remove(apple.measure(40))
        XCTAssertEqual(stock[apple]?.value, 60)
    }

    func testRemoveAcrossMeasures() throws {
        var stock = try Inventory([apple.measure(100)])
        try stock.remove(XCTUnwrap(apple.measure(1, in: "carton")))
        XCTAssertEqual(stock[apple]?.value, 52) // 100 - 48
    }

    func testRemovingMoreThanHeldThrows() throws {
        var stock = try Inventory([apple.measure(10)])
        XCTAssertThrowsError(try stock.remove(apple.measure(11))) { error in
            guard case let .insufficient(substance, held, requested)? = error as? InventoryError else {
                return XCTFail("expected insufficient, got \(error)")
            }
            XCTAssertEqual(substance, "apple")
            XCTAssertEqual(held.value, 10)
            XCTAssertEqual(requested.value, 11)
        }
        XCTAssertEqual(stock[apple]?.value, 10, "a failed removal must not mutate the inventory")
    }

    func testRemovingFromNothingThrows() throws {
        var stock = Inventory()
        XCTAssertThrowsError(try stock.remove(apple.measure(1)))
        XCTAssertTrue(stock.isEmpty)
    }

    func testAllowingNegativeModelsADebt() throws {
        var stock = try Inventory([apple.measure(10)])
        try stock.remove(apple.measure(25), allowingNegative: true)
        XCTAssertEqual(stock[apple]?.value, -15)
    }

    func testRemoveAll() throws {
        var stock = try Inventory([apple.measure(10), flour.measure(5)])
        XCTAssertEqual(stock.removeAll(of: apple)?.value, 10)
        XCTAssertFalse(stock.holds(apple))
        XCTAssertTrue(stock.holds(flour))
        XCTAssertNil(stock.removeAll(of: apple))
    }

    // MARK: Zero pruning

    func testHoldingReachingZeroIsDropped() throws {
        var stock = try Inventory([apple.measure(10), flour.measure(5)])
        try stock.remove(apple.measure(10))

        XCTAssertNil(stock[apple])
        XCTAssertFalse(stock.holds(apple))
        XCTAssertEqual(stock.count, 1, "count is the number of substances actually held")
        XCTAssertEqual(stock.substanceIDs, ["flour"])
    }

    func testAddingZeroHoldsNothing() throws {
        var stock = Inventory()
        try stock.add(apple.measure(0))
        XCTAssertTrue(stock.isEmpty)
    }

    // MARK: Combining

    func testMerge() throws {
        let a = try Inventory([apple.measure(10), flour.measure(100)])
        let b = try Inventory([apple.measure(5), pie.measure(2)])

        let sum = try a + b
        XCTAssertEqual(sum.count, 3)
        XCTAssertEqual(sum[apple]?.value, 15)
        XCTAssertEqual(sum[flour]?.value, 100)
        XCTAssertEqual(sum[pie]?.value, 2)
        XCTAssertEqual(a.count, 2, "operands must be untouched")
    }

    func testDifference() throws {
        let a = try Inventory([apple.measure(10), flour.measure(100)])
        let b = try Inventory([apple.measure(4)])

        let diff = try a - b
        XCTAssertEqual(diff[apple]?.value, 6)
        XCTAssertEqual(diff[flour]?.value, 100)
    }

    func testDifferenceGuardsInsufficiency() throws {
        let a = try Inventory([apple.measure(1)])
        let b = try Inventory([apple.measure(2)])
        XCTAssertThrowsError(try a - b)
    }

    func testCompoundAssignment() throws {
        var stock = try Inventory([apple.measure(10)])
        try stock += Inventory([apple.measure(5)])
        XCTAssertEqual(stock[apple]?.value, 15)
        try stock -= Inventory([apple.measure(3)])
        XCTAssertEqual(stock[apple]?.value, 12)
    }

    func testScaling() throws {
        let stock = try Inventory([apple.measure(10), flour.measure(100)])

        let doubled = stock * 2
        XCTAssertEqual(doubled[apple]?.value, 20)
        XCTAssertEqual(doubled[flour]?.value, 200)

        let halved = stock / 2
        XCTAssertEqual(halved[apple]?.value, 5)

        XCTAssertTrue((stock * 0).isEmpty, "scaling to zero holds nothing")
    }

    // MARK: Totalling — the Phase 2 bridges doing work

    func testTotalMassAcrossSubstances() throws {
        let stock = try Inventory([apple.measure(10), flour.measure(500)])

        // 10 apples at 150 g each, plus 500 g of flour.
        let weight = try stock.total(in: .gram, via: substances)
        XCTAssertEqual(weight.value, 2000, accuracy: 1e-6)
    }

    func testTotalCountOfCountableSubstances() throws {
        let stock = try Inventory([apple.measure(12), pie.measure(2)])

        // 12 apples plus 2 pies, counted as items.
        let items = try stock.total(in: .each, via: substances)
        XCTAssertEqual(items.value, 14, accuracy: 1e-9)
    }

    func testTotalThrowsWhenAHoldingCannotReachTheUnit() throws {
        let unbridged = try SubstanceRegistryBuilder().define("mystery").registry()
        let mystery = try unbridged.require("mystery")
        let stock = try Inventory([mystery.measure(1)])

        XCTAssertThrowsError(try stock.total(in: .gram, via: unbridged))
    }

    func testTotalOfEmptyInventoryIsZero() throws {
        let total = try Inventory().total(in: .gram, via: substances)
        XCTAssertEqual(total.value, 0)
    }

    // MARK: Equality and description

    func testEquality() throws {
        XCTAssertEqual(try Inventory([apple.measure(10)]), try Inventory([apple.measure(10)]))
        XCTAssertNotEqual(try Inventory([apple.measure(10)]), try Inventory([apple.measure(11)]))
        XCTAssertNotEqual(try Inventory([apple.measure(10)]), Inventory())
    }

    func testDescriptionIsOrderedBySubstance() throws {
        let stock = try Inventory([pie.measure(1), apple.measure(2), flour.measure(3)])
        XCTAssertEqual(stock.description, "[2.0 apple, 3.0 flour, 1.0 pie]")
    }

    // MARK: Codable

    func testCodableRoundTrip() throws {
        let original = try Inventory([apple.measure(10), flour.measure(250)])
        let data = try JSONEncoder().encode(original)

        // Substance units are minted at runtime, so decoding needs the registry.
        let decoder = JSONDecoder()
        decoder.userInfo[Unit.registryUserInfoKey] = substances.units
        XCTAssertEqual(try decoder.decode(Inventory.self, from: data), original)
    }

    func testEncodesAsAnArrayOfHoldings() throws {
        let stock = try Inventory([apple.measure(10)])
        let json = try XCTUnwrap(String(data: JSONEncoder().encode(stock), encoding: .utf8))
        XCTAssertTrue(json.hasPrefix("["), json)
        XCTAssertTrue(json.contains("apple"), json)
    }

    func testDecodingWithoutTheRegistryFails() throws {
        let data = try JSONEncoder().encode(try Inventory([apple.measure(10)]))
        // Without the registry in userInfo, "apple" is not a known symbol.
        XCTAssertThrowsError(try JSONDecoder().decode(Inventory.self, from: data))
    }
}

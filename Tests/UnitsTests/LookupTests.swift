@testable import Units
import XCTest

final class LookupTests: XCTestCase {
    private func registry() throws -> Registry {
        try RegistryBuilder()
            .addAlias("kilometres", "kilometers", "kms", forSymbol: "km")
            .addAlias("miles", forSymbol: "mi")
            .addAlias("hours", "hrs", forSymbol: "hr")
            .addAlias("fl oz", forSymbol: "fl_oz")
            .registry()
    }

    func testMatchesSymbolNameAndAlias() throws {
        let registry = try registry()
        XCTAssertEqual(try Unit(matching: "km", registry: registry), .kilometer)
        XCTAssertEqual(try Unit(matching: "kilometer", registry: registry), .kilometer)
        XCTAssertEqual(try Unit(matching: "kilometres", registry: registry), .kilometer)
        XCTAssertEqual(try Unit(matching: "fl oz", registry: registry), .fluidOunce)
    }

    func testNamesAndAliasesIgnoreCase() throws {
        let registry = try registry()
        XCTAssertEqual(try Unit(matching: "Kilometres", registry: registry), .kilometer)
        XCTAssertEqual(try Unit(matching: "NAUTICALMILE", registry: registry), .nauticalMile)
    }

    func testSymbolsKeepCase() throws {
        // `mm` and `Mm` are different units; a symbol is never matched ignoring case.
        XCTAssertEqual(try Unit(matching: "mm"), .millimeter)
        XCTAssertEqual(try Unit(matching: "Mm"), .megameter)
        XCTAssertThrowsError(try Unit(matching: "MM"))
    }

    func testCompositeMatchesEachPart() throws {
        let registry = try registry()
        XCTAssertEqual(try Unit(matching: "miles/hours", registry: registry), Unit.mile / .hour)
        XCTAssertEqual(try Unit(matching: "kilometres^2", registry: registry), Unit.kilometer.pow(2))
        // Two spellings of one unit combine; cancelling ones leave no unit.
        XCTAssertEqual(try Unit(matching: "km*kilometres", registry: registry), Unit.kilometer.pow(2))
        XCTAssertEqual(try Unit(matching: "km/kilometres", registry: registry), Unit.none)
    }

    func testUnknownThrows() {
        XCTAssertThrowsError(try Unit(matching: "furlongs"))
        XCTAssertThrowsError(try Unit(matching: ""))
    }

    func testAliasRules() throws {
        // Unknown target
        XCTAssertThrowsError(try RegistryBuilder().addAlias("x", forSymbol: "nope"))
        // Operators and empty
        XCTAssertThrowsError(try RegistryBuilder().addAlias("m/s", forSymbol: "m"))
        XCTAssertThrowsError(try RegistryBuilder().addAlias(" ", forSymbol: "m"))
        // Shadowing another unit's symbol, name or alias
        XCTAssertThrowsError(try RegistryBuilder().addAlias("ft", forSymbol: "m"))
        XCTAssertThrowsError(try RegistryBuilder().addAlias("foot", forSymbol: "m"))
        XCTAssertThrowsError(try RegistryBuilder().addAlias("x", forSymbol: "m").addAlias("x", forSymbol: "ft"))
        // Re-adding a unit's own name or an existing alias is harmless
        XCTAssertNoThrow(try RegistryBuilder().addAlias("meter", forSymbol: "m").addAlias("meter", forSymbol: "m"))
        // A new unit may not take an existing alias as its symbol or name
        XCTAssertThrowsError(
            try RegistryBuilder().addAlias("zz", forSymbol: "m")
                .addUnit(name: "other", symbol: "zz", dimension: [.length: 1])
        )
        XCTAssertThrowsError(
            try RegistryBuilder().addAlias("zz", forSymbol: "m")
                .addUnit(name: "zz", symbol: "zq", dimension: [.length: 1])
        )
    }

    func testAmbiguousFoldIsNotMatched() throws {
        // "Pt" and "pt" fold to the same key but name different units, so neither
        // matches by case-insensitive lookup; exact spellings still do.
        let registry = try RegistryBuilder()
            .addAlias("Pts", forSymbol: "pt")
            .addAlias("pts", forSymbol: "qt")
            .registry()
        XCTAssertEqual(try Unit(matching: "Pts", registry: registry), .pint)
        XCTAssertEqual(try Unit(matching: "pts", registry: registry), .quart)
        XCTAssertThrowsError(try Unit(matching: "PTS", registry: registry))
    }

    func testFailableInitUsesGivenRegistry() throws {
        let registry = try RegistryBuilder()
            .addUnit(name: "centifoot", symbol: "cft", dimension: [.length: 1], coefficient: 0.003048)
            .registry()
        XCTAssertNotNil(Unit("cft", registry: registry))
        XCTAssertNil(Unit("cft"))
    }

    func testDisplaySymbol() throws {
        XCTAssertEqual(Unit.meter.displaySymbol, "m")
        XCTAssertEqual(Unit.meter.pow(2).displaySymbol, "m²")
        XCTAssertEqual((Unit.kilogram * .meter / Unit.second.pow(2)).displaySymbol, "kg·m/s²")
        XCTAssertEqual(Unit.second.pow(-1).displaySymbol, "1/s")
        XCTAssertEqual(Unit.meter.pow(12).displaySymbol, "m¹²")
        XCTAssertEqual(Unit.none.displaySymbol, "none")
        XCTAssertEqual(Unit.displayForm(of: "m^-3"), "m⁻³")
    }
}

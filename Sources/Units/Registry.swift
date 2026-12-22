/// UnitRegistry defines a structure that contains all defined units. This ensures
/// that we are able to parse to and from unit symbol representations.
public final class Registry: Sendable {
    public static let `default`: Registry = RegistryBuilder().registry()

    // Quick access based on symbol
    private let symbolMap: [String: DefinedUnit]
    // Quick access based on name
    private let nameMap: [String: DefinedUnit]
    // Extra spellings (plurals, alternate names) added with `RegistryBuilder.addAlias`
    private let aliasMap: [String: DefinedUnit]
    // Lowercased names and aliases. A key that two different units fold to is left out,
    // so case-insensitive matching never picks one of them silently.
    private let foldedMap: [String: DefinedUnit]

    /// Internal - use the RegistryBuilder to create a new registry.
    init(symbolMap: [String: DefinedUnit], nameMap: [String: DefinedUnit], aliasMap: [String: DefinedUnit] = [:]) {
        self.symbolMap = symbolMap
        self.nameMap = nameMap
        self.aliasMap = aliasMap

        var folded = [String: DefinedUnit]()
        var ambiguous = Set<String>()
        for (key, unit) in nameMap.merging(aliasMap, uniquingKeysWith: { name, _ in name }) {
            let lower = key.lowercased()
            if let existing = folded[lower], existing != unit {
                ambiguous.insert(lower)
            } else {
                folded[lower] = unit
            }
        }
        for key in ambiguous {
            folded[key] = nil
        }
        foldedMap = folded
    }

    /// Returns a list of defined units and their exponents, given a composite unit symbol. It is expected that the caller has
    /// verified that this is a composite unit.
    func compositeUnitsFromSymbol(symbol: String) throws -> [DefinedUnit: Int] {
        try compositeUnits(from: symbol, resolve: getUnit(bySymbol:))
    }

    /// Like `compositeUnitsFromSymbol`, but each sub-unit may be any spelling `getUnit(matching:)` accepts.
    func compositeUnits(matching text: String) throws -> [DefinedUnit: Int] {
        try compositeUnits(from: text, resolve: getUnit(matching:))
    }

    private func compositeUnits(
        from equation: String,
        resolve: (String) throws -> DefinedUnit
    ) throws -> [DefinedUnit: Int] {
        let symbolsAndExponents = try deserializeSymbolicEquation(equation)

        var compositeUnits = [DefinedUnit: Int]()
        for (subUnitText, exponent) in symbolsAndExponents {
            guard exponent != 0 else {
                continue
            }
            let definedUnit = try resolve(subUnitText)
            compositeUnits[definedUnit, default: 0] += exponent
        }
        return compositeUnits.filter { $0.value != 0 }
    }

    /// Returns a defined unit given a defined unit symbol. It is expected that the caller has
    /// verified that this is not a composite unit.
    func getUnit(bySymbol symbol: String) throws -> DefinedUnit {
        guard let definedUnit = symbolMap[symbol] else {
            throw UnitError.unitNotFound(message: "Symbol '\(symbol)' not recognized")
        }
        return definedUnit
    }

    /// Returns a defined unit given a defined unit name. It is expected that the caller has
    /// verified that this is not a composite unit.
    func getUnit(byName name: String) throws -> DefinedUnit {
        guard let definedUnit = nameMap[name] else {
            throw UnitError.unitNotFound(message: "Name '\(name)' not recognized")
        }
        return definedUnit
    }

    /// Returns a defined unit for any of its spellings, tried in this order: exact symbol, exact name,
    /// exact alias, then name or alias ignoring case. Symbols are never matched ignoring case,
    /// because many differ only by case (`mm` millimeter, `Mm` megameter).
    func getUnit(matching text: String) throws -> DefinedUnit {
        if let unit = symbolMap[text] ?? nameMap[text] ?? aliasMap[text] ?? foldedMap[text.lowercased()] {
            return unit
        }
        throw UnitError.unitNotFound(message: "'\(text)' not recognized")
    }

    /// Returns all units currently defined by the registry
    public func allUnits() -> [Unit] {
        var allUnits = [Unit]()
        for (_, unit) in symbolMap {
            allUnits.append(Unit(definedBy: unit))
        }
        return allUnits
    }
}

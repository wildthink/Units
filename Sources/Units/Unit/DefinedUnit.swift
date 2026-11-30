/// A predefined unit, which has an identifying symbol, defined quantity, and conversion information.
//# ai:section: "Unit definitions"
//# ai:why: conversion is affine, not scalar: a unit carries both a coefficient and a constant, so that Celsius and Fahrenheit can be expressed.
struct DefinedUnit: Hashable, Sendable {
    let name: String
    let symbol: String
    let dimension: [Quantity: Int]
    let coefficient: Double
    let constant: Double

    //# ai:invariant: a symbol is non-empty and contains none of `*`, `/`, `^` or a space.
    //# ai:why: composite symbols are parsed by splitting on those operators, so a symbol containing one could never be read back.
    init(name: String, symbol: String, dimension: [Quantity: Int], coefficient: Double = 1, constant: Double = 0) throws {
        guard !symbol.isEmpty else {
            throw UnitError.invalidSymbol(message: "Symbol cannot be empty")
        }
        for operatorSymbol in OperatorSymbols.allCases {
            guard !symbol.contains(operatorSymbol.rawValue) else {
                throw UnitError.invalidSymbol(message: "'\(name)' Symbol cannot contain '\(operatorSymbol.rawValue)'")
            }
        }
        guard !symbol.contains(" ") else {
            throw UnitError.invalidSymbol(message: "'\(name)' Symbol cannot contain spaces")
        }

        self.name = name
        self.symbol = symbol
        self.dimension = dimension
        self.coefficient = coefficient
        self.constant = constant
    }
}

extension DefinedUnit: Equatable {
    public static func == (lhs: DefinedUnit, rhs: DefinedUnit) -> Bool {
        return lhs.symbol == rhs.symbol
    }
}

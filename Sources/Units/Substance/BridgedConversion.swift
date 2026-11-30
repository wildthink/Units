import Foundation

// MARK: - Bridged conversion

public extension Measurement {
    /// Convert to a unit in a *different* dimension by way of a substance's bridge rates.
    ///
    /// Plain ``convert(to:)`` requires dimensional equivalence, so it cannot answer
    /// "what do 288 apples weigh?" — apples and grams are different dimensions by design.
    /// This overload consults the substances' bridges and applies them:
    ///
    /// ```swift
    /// let apples = try substances.measure(288, of: "apple")
    /// try apples.convert(to: .kilogram, via: substances)   // 43.2 kg, through 150 g/apple
    /// ```
    ///
    /// A bridge is applied by multiplication, which is ordinary dimensional arithmetic, so the
    /// substance cancels out of the result. Chains are followed when a single bridge does not
    /// reach the target — `each` → `apple` → `g` — up to a small depth limit.
    ///
    /// When the units *are* dimensionally equivalent this is exactly ``convert(to:)``, so it is
    /// always safe to reach for this overload when a substance may be involved.
    ///
    /// - Parameters:
    ///   - newUnit: The unit to convert to.
    ///   - substances: The registry whose bridges may be used.
    /// - Throws: ``SubstanceError/noBridge(from:to:)`` if no chain of bridges connects the two,
    ///   or `UnitError` if a conversion along the way is invalid.
    //# ai:section: "Substances"
    //# ai:spec: delegates to `convert(to:)` when the units already share a dimension, so this overload is always safe to prefer when a substance may be involved.
    func convert(to newUnit: Unit, via substances: SubstanceRegistry) throws -> Measurement {
        // Same dimension: no bridge needed.
        if unit.isDimensionallyEquivalent(to: newUnit) {
            return try convert(to: newUnit)
        }

        guard let bridged = substances.bridge(self, to: newUnit) else {
            throw SubstanceError.noBridge(from: unit.symbol, to: newUnit.symbol)
        }
        return try bridged.convert(to: newUnit)
    }
}

public extension SubstanceRegistry {
    /// Convert a measurement to another unit, using bridges when the dimensions differ.
    ///
    /// The member form of ``Measurement/convert(to:via:)``.
    func convert(_ measurement: Measurement, to newUnit: Unit) throws -> Measurement {
        try measurement.convert(to: newUnit, via: self)
    }

    /// Total a measurement of a substance as a plain count, for countable substances.
    ///
    /// ```swift
    /// try substances.count(of: cartons)   // 2 apple.carton -> 96 ea
    /// ```
    func count(of measurement: Measurement) throws -> Measurement {
        try measurement.convert(to: .each, via: self)
    }
}

// MARK: - Path search

extension SubstanceRegistry {
    /// The deepest chain of bridges that will be followed. One hop covers `apple -> g`; two
    /// covers `ea -> apple -> g`; beyond three, a definition set is almost certainly modelling
    /// something else.
    static let maxBridgeDepth = 3

    /// Multiply `measurement` by bridges until its dimension matches `target`'s.
    ///
    /// Breadth-first, so the shortest chain wins. Two prunes keep the branching factor at a
    /// handful regardless of how many substances are registered:
    ///
    /// - a bridge is applied *forward* only if its substance is present in the current
    ///   dimension at a positive exponent — i.e. there is something for it to cancel;
    /// - a bridge is applied *inverted* only if its substance sits at a negative exponent in
    ///   the current dimension (so inverting cancels it) or the **target** dimension asks for
    ///   that substance (so we are trying to arrive at it).
    ///
    /// Candidates are visited in sorted order so the result never depends on dictionary
    /// iteration order.
    //# ai:invariant: candidates are generated in sorted order, so a result never depends on dictionary iteration order.
    //# ai:warn: the two prunes in `steps(from:wanted:)` are what keep this tractable; both are required for correctness, not just speed. Dropping the negative-exponent case breaks every reverse chain.
    func bridge(_ measurement: Measurement, to target: Unit) -> Measurement? {
        let targetDimension = target.dimension
        let wanted = Set(targetDimension.compactMap { quantity, exponent in
            exponent != 0 ? quantity.substanceID : nil
        })

        var queue: [(measurement: Measurement, depth: Int)] = [(measurement, 0)]
        var visited: Set<String> = [measurement.unit.symbol]

        while !queue.isEmpty {
            let (current, depth) = queue.removeFirst()
            if depth >= Self.maxBridgeDepth { continue }

            for candidate in steps(from: current, wanted: wanted) {
                if candidate.unit.isDimensionallyEquivalent(to: target) {
                    return candidate
                }
                guard visited.insert(candidate.unit.symbol).inserted else { continue }
                queue.append((candidate, depth + 1))
            }
        }
        return nil
    }

    /// Every bridge application available from this measurement, in a deterministic order.
    private func steps(from current: Measurement, wanted: Set<String>) -> [Measurement] {
        let dimension = current.unit.dimension
        var results: [Measurement] = []

        for substance in allSubstances {
            let presentExponent = dimension[substance.dimension] ?? 0

            // Forward: cancel this substance out of the current dimension.
            if presentExponent > 0 {
                for bridge in substance.bridges {
                    results.append(current * bridge)
                }
            }

            // Inverted: cancel a substance stuck in the denominator, or introduce one the
            // target asks for. Reaching `g -> pie` needs both: invert pie's bridge to arrive
            // at pie, then invert apple's to clear the `apple^-1` that leaves behind.
            let cancelsDenominator = presentExponent < 0
            let arrivesAtTarget = presentExponent == 0 && wanted.contains(substance.id)
            if cancelsDenominator || arrivesAtTarget {
                for bridge in substance.bridges {
                    results.append(current * bridge.pow(-1))
                }
            }
        }
        return results
    }
}

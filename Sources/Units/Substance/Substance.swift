import Foundation

/**
 Quantum means that which is divisible into two or more constituent parts,
 of which each is by nature a one and a this. A quantum is a plurality if it is numerable,
 a magnitude if it is measurable. Plurality means that which is divisible potentially into
 non-continuous parts, magnitude that which is divisible into continuous parts.

 — Aristotle, Metaphysics, Book V, Ch. 11-14
 */

/// A named material, good, or kind of thing that quantities can be measured in.
///
/// A substance occupies a `Quantity` dimension of its own, so measurements of different
/// substances cannot be added, cancelled, or silently mixed:
///
/// ```swift
/// let apples = substances.measure(288, of: "apple")
/// let people = substances.measure(4, of: "person")
/// try apples + people   // throws UnitError.incompatibleUnits
/// ```
///
/// Within a substance, derived `measures` convert freely, because they share its dimension:
///
/// ```swift
/// try apples.convert(to: cartons)   // 288 apple -> 6 apple.carton
/// ```
///
/// Crossing *out* of the substance — "how much does an apple weigh?" — is a `bridge`: a rate
/// measurement with the substance in its denominator. Bridges are applied by multiplication,
/// which is ordinary dimensional arithmetic:
///
/// ```swift
/// apples * substance.bridges[0]   // 288 apple * 150 g/apple -> 43200 g
/// ```
///
/// This is the same mechanism for molar mass (`g/mol`), density (`g/mL`), and pack weight
/// (`kg/each`). ``SubstanceRegistry`` stores them so that conversion can find them on its own.
///
/// Substances are identified by ``id`` alone: two substances with the same identifier are
/// considered the same substance regardless of the units attached to them.
//# ai:section: "Substances"
//# ai:why: each substance occupies a dimension of its own, so the dimensional analysis the package already performs is what keeps materials apart. Units on one shared dimension would be interchangeable, letting apples and people add and cancel.
//# ai:invariant: identity is `id` alone; `==` and `hash` ignore every attached unit.
//# ai:see: Inventory
public struct Substance: Identifiable, Hashable, Sendable {
    /// The stable identifier, and the symbol of the substance's base unit — e.g. `"apple"`.
    public let id: String

    /// A human-readable name. Defaults to ``id``.
    public let name: String

    /// The dimension this substance occupies, `Quantity.substance(id)`.
    public let dimension: Quantity

    /// The unit of one: a measurement of `1 apple` is `1` in this unit.
    public let base: Unit

    /// Derived units on this substance's dimension, such as `apple.carton` at 48 apples.
    ///
    /// Keyed by the bare suffix (`"carton"`); the unit's own symbol is `"apple.carton"`.
    public let measures: [String: Unit]

    /// Rates that convert out of this substance's dimension, each with the substance at
    /// exponent -1 — for example `150 g/apple`, `18.015 g/mol`, `1 ea/apple`.
    public let bridges: [Measurement]

    /// Whether this substance is counted in discrete items rather than measured continuously.
    ///
    /// Aristotle's *plurality*. A countable substance is automatically given a bridge to
    /// `Unit.each`, so its holdings can be totalled as a plain count.
    public let isCountable: Bool

    init(
        id: String,
        name: String,
        dimension: Quantity,
        base: Unit,
        measures: [String: Unit],
        bridges: [Measurement],
        isCountable: Bool
    ) {
        self.id = id
        self.name = name
        self.dimension = dimension
        self.base = base
        self.measures = measures
        self.bridges = bridges
        self.isCountable = isCountable
    }

    /// A magnitude measured in this substance's base unit.
    public func measure(_ magnitude: Double) -> Measurement {
        Measurement(value: magnitude, unit: base)
    }

    /// A magnitude measured in one of this substance's derived measures.
    /// - Returns: `nil` if this substance has no measure by that name.
    public func measure(_ magnitude: Double, in measureName: String) -> Measurement? {
        measures[measureName].map { Measurement(value: magnitude, unit: $0) }
    }

    /// The unit for a derived measure, by its bare suffix — `unit("carton")` is `apple.carton`.
    public func unit(_ measureName: String) -> Unit? {
        measures[measureName]
    }

    /// Every unit on this substance's dimension, base first.
    public var allUnits: [Unit] {
        [base] + measures.keys.sorted().compactMap { measures[$0] }
    }

    /// Whether the measurement is expressed in a unit of this substance.
    public func owns(_ measurement: Measurement) -> Bool {
        measurement.unit.dimension[dimension] != nil
    }

    // MARK: Identity

    public static func == (lhs: Substance, rhs: Substance) -> Bool { lhs.id == rhs.id }

    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension Substance: CustomStringConvertible {
    public var description: String { id }
}

// MARK: - Recognizing a substance from a measurement

public extension Measurement {
    /// The identifier of the single substance this measurement is expressed in, or `nil`.
    ///
    /// A measurement is "of" a substance when exactly one substance dimension appears in its
    /// unit, at exponent 1 — `288 apple` and `2 apple.carton` both yield `"apple"`. A rate such
    /// as `apple/person` mixes two substances, and `150 g/apple` has apples in the denominator;
    /// neither is a quantity *of* a substance, so both yield `nil`, as does a plain `5 kg`.
    ///
    /// This reads the dimension alone, so it needs no registry.
    var substanceID: String? {
        var found: String?
        for (quantity, exponent) in unit.dimension {
            guard let id = quantity.substanceID else { continue }
            if exponent != 1 { return nil }
            if found != nil { return nil } // more than one substance
            found = id
        }
        return found
    }
}

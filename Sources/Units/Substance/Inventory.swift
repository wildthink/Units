import Foundation

/// Errors raised while holding quantities in an ``Inventory``.
public enum InventoryError: Error, Equatable {
    /// The measurement is not a quantity *of* a single substance, so there is nothing to hold
    /// it under. See ``Measurement/substanceID``.
    case notASubstance(unit: String)
    /// Removing this much would leave a negative holding. Pass `allowingNegative: true` to
    /// permit it.
    case insufficient(substance: String, held: Measurement, requested: Measurement)
}

/// A holding of quantities, at most one per substance.
///
/// An inventory is keyed by substance, so adding to it merges rather than appends — and because
/// every measurement of a substance shares that substance's dimension, merging converts rather
/// than rejecting:
///
/// ```swift
/// var stock = Inventory()
/// try stock.add(apple.measure(96))                      // 96 apple
/// try stock.add(apple.measure(2, in: "carton")!)        // + 2 cartons
/// stock[apple]?.value                                   // 192 apple
/// ```
///
/// Different substances never merge, because they never share a dimension. Removing more than
/// is held throws unless explicitly allowed, and a holding that reaches exactly zero is dropped,
/// so ``count`` is the number of substances actually held.
///
/// ### Serialization
///
/// An inventory encodes as an array of its holdings; each substance is recovered from its unit.
/// Because substance units are minted at runtime, decoding needs the registry:
///
/// ```swift
/// let decoder = JSONDecoder()
/// decoder.userInfo[Unit.registryUserInfoKey] = substances.units
/// let stock = try decoder.decode(Inventory.self, from: data)
/// ```
//# ai:section: "Inventory"
//# ai:invariant: at most one holding per substance, each in a unit of that substance, and never a holding of exactly zero.
//# ai:spec: `remove` throws rather than going negative, and leaves the inventory untouched when it fails. `add` is unguarded arithmetic; `remove` is the guarded path.
//# ai:warn: zero-pruning tests exact equality, not an epsilon, so floating-point residue is reported honestly rather than hidden behind a tolerance.
//# ai:see: Substance
public struct Inventory: Equatable, Sendable {
    /// Holdings by substance identifier. Each value's unit belongs to that substance.
    private var storage: [String: Measurement]

    /// An empty inventory.
    public init() {
        storage = [:]
    }

    /// An inventory holding the given measurements, merging any that share a substance.
    /// - Throws: ``InventoryError/notASubstance(unit:)`` if a measurement is not of one substance.
    public init(_ holdings: [Measurement]) throws {
        storage = [:]
        for holding in holdings {
            try add(holding)
        }
    }

    // MARK: Reading

    /// The number of distinct substances held.
    public var count: Int { storage.count }

    /// Whether nothing is held.
    public var isEmpty: Bool { storage.isEmpty }

    /// The identifiers of every substance held, sorted.
    public var substanceIDs: [String] { storage.keys.sorted() }

    /// Every holding, ordered by substance identifier.
    public var holdings: [Measurement] { substanceIDs.compactMap { storage[$0] } }

    /// The quantity held of the substance with this identifier, if any.
    public subscript(id: String) -> Measurement? { storage[id] }

    /// The quantity held of this substance, if any.
    public subscript(substance: Substance) -> Measurement? { storage[substance.id] }

    /// Whether any quantity of this substance is held.
    public func holds(_ substance: Substance) -> Bool { storage[substance.id] != nil }

    // MARK: Adding

    /// Add a quantity, merging it into any existing holding of the same substance.
    ///
    /// Performs no sufficiency check: adding a negative measurement will drive a holding
    /// negative. ``remove(_:)`` is the guarded path.
    ///
    /// - Throws: ``InventoryError/notASubstance(unit:)`` if the measurement is not of one
    ///   substance, or `UnitError` if it cannot be converted to the existing holding's unit.
    public mutating func add(_ measure: Measurement) throws {
        let id = try Self.substanceID(of: measure)
        if let held = storage[id] {
            storage[id] = try held + measure
        } else {
            storage[id] = measure
        }
        prune(id)
    }

    /// An inventory with this quantity added.
    public func adding(_ measure: Measurement) throws -> Inventory {
        var copy = self
        try copy.add(measure)
        return copy
    }

    // MARK: Removing

    /// Remove a quantity of a substance.
    ///
    /// - Parameters:
    ///   - measure: The quantity to remove.
    ///   - allowingNegative: When `false` (the default), removing more than is held throws
    ///     ``InventoryError/insufficient(substance:held:requested:)``. When `true`, the holding
    ///     is allowed to go negative, which models a debt or backorder.
    public mutating func remove(_ measure: Measurement, allowingNegative: Bool = false) throws {
        let id = try Self.substanceID(of: measure)
        let held = storage[id] ?? Measurement(value: 0, unit: measure.unit)
        let remaining = try held - measure

        if !allowingNegative, remaining.value < 0 {
            throw InventoryError.insufficient(substance: id, held: held, requested: measure)
        }
        storage[id] = remaining
        prune(id)
    }

    /// An inventory with this quantity removed.
    public func removing(_ measure: Measurement, allowingNegative: Bool = false) throws -> Inventory {
        var copy = self
        try copy.remove(measure, allowingNegative: allowingNegative)
        return copy
    }

    /// Remove every holding of this substance, returning what was held.
    @discardableResult
    public mutating func removeAll(of substance: Substance) -> Measurement? {
        storage.removeValue(forKey: substance.id)
    }

    // MARK: Combining

    /// Merge two inventories.
    public static func + (lhs: Inventory, rhs: Inventory) throws -> Inventory {
        var result = lhs
        for holding in rhs.holdings {
            try result.add(holding)
        }
        return result
    }

    /// Remove every holding of `rhs` from `lhs`.
    /// - Throws: ``InventoryError/insufficient(substance:held:requested:)`` if any holding
    ///   would go negative.
    public static func - (lhs: Inventory, rhs: Inventory) throws -> Inventory {
        var result = lhs
        for holding in rhs.holdings {
            try result.remove(holding)
        }
        return result
    }

    public static func += (lhs: inout Inventory, rhs: Inventory) throws {
        lhs = try lhs + rhs
    }

    public static func -= (lhs: inout Inventory, rhs: Inventory) throws {
        lhs = try lhs - rhs
    }

    /// Scale every holding by a factor. Scaling by zero empties the inventory.
    public func scaled(by factor: Double) -> Inventory {
        var result = Inventory()
        for (id, holding) in storage {
            let scaled = Measurement(value: holding.value * factor, unit: holding.unit)
            if scaled.value != 0 {
                result.storage[id] = scaled
            }
        }
        return result
    }

    public static func * (lhs: Inventory, rhs: Double) -> Inventory { lhs.scaled(by: rhs) }

    public static func / (lhs: Inventory, rhs: Double) -> Inventory { lhs.scaled(by: 1 / rhs) }

    // MARK: Totalling across substances

    /// Total every holding in a common unit, bridging out of each substance's dimension.
    ///
    /// ```swift
    /// try stock.total(in: .kilogram, via: substances)   // what the whole inventory weighs
    /// try stock.total(in: .each, via: substances)       // how many items it holds
    /// ```
    ///
    /// - Throws: ``SubstanceError/noBridge(from:to:)`` if any holding cannot reach `unit`.
    public func total(in unit: Unit, via substances: SubstanceRegistry) throws -> Measurement {
        var sum = Measurement(value: 0, unit: unit)
        for holding in holdings {
            sum = try sum + holding.convert(to: unit, via: substances)
        }
        return sum
    }

    // MARK: Helpers

    /// Drop a holding that has reached exactly zero, so `count` means "substances held".
    private mutating func prune(_ id: String) {
        if storage[id]?.value == 0 {
            storage.removeValue(forKey: id)
        }
    }

    private static func substanceID(of measure: Measurement) throws -> String {
        guard let id = measure.substanceID else {
            throw InventoryError.notASubstance(unit: measure.unit.symbol)
        }
        return id
    }
}

// MARK: - CustomStringConvertible

extension Inventory: CustomStringConvertible {
    public var description: String {
        isEmpty ? "[]" : "[" + holdings.map(\.description).joined(separator: ", ") + "]"
    }
}

// MARK: - Codable

extension Inventory: Codable {
    /// Encodes as an array of holdings, ordered by substance identifier. The substance of each
    /// holding is recovered from its unit on decode.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(holdings)
    }

    public init(from decoder: Decoder) throws {
        let holdings = try decoder.singleValueContainer().decode([Measurement].self)
        try self.init(holdings)
    }
}

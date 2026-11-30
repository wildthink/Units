import Foundation

/// Errors raised while defining or resolving substances.
public enum SubstanceError: Error, Equatable {
    /// Two substances were defined with the same identifier.
    case duplicateSubstance(id: String)
    /// A substance declared a measure name twice, or one colliding with its base unit.
    case duplicateMeasure(substance: String, measure: String)
    /// A bridge expression could not be parsed as a measurement.
    case unparsableBridge(substance: String, expression: String)
    /// A bridge did not reference its substance at exponent -1 (or +1, which is inverted
    /// automatically). A bridge must be a rate *per* the substance, e.g. `150 g/apple`.
    case malformedBridge(substance: String, expression: String, reason: String)
    /// No substance is registered under this identifier.
    case unknownSubstance(id: String)
    /// No chain of bridges connects these two units.
    case noBridge(from: String, to: String)
}

/// A set of ``Substance`` definitions together with the ``Registry`` of units they minted.
///
/// Build one with ``SubstanceRegistryBuilder``, either programmatically or from a
/// ``SubstanceManifest`` decoded from content files.
public final class SubstanceRegistry: Sendable {
    /// The unit registry containing every default unit plus one unit per substance measure.
    /// Pass this wherever the package takes a `registry:` argument.
    public let units: Registry

    private let substancesByID: [String: Substance]

    init(units: Registry, substances: [String: Substance]) {
        self.units = units
        substancesByID = substances
    }

    /// The substance registered under `id`, if any.
    public func substance(_ id: String) -> Substance? {
        substancesByID[id]
    }

    /// The substance registered under `id`.
    /// - Throws: ``SubstanceError/unknownSubstance(id:)`` if it is not registered.
    public func require(_ id: String) throws -> Substance {
        guard let substance = substancesByID[id] else {
            throw SubstanceError.unknownSubstance(id: id)
        }
        return substance
    }

    public subscript(id: String) -> Substance? { substancesByID[id] }

    /// Every registered substance, ordered by identifier.
    public var allSubstances: [Substance] {
        substancesByID.keys.sorted().compactMap { substancesByID[$0] }
    }

    /// The substance a measurement is expressed in, if its unit carries a substance dimension.
    ///
    /// A measurement whose unit mixes two substances — which ordinary arithmetic can produce,
    /// e.g. `apple/person` — has no single owner, so this returns `nil`.
    public func substance(of measurement: Measurement) -> Substance? {
        let ids = measurement.unit.dimension.keys.compactMap(\.substanceID)
        guard ids.count == 1, let id = ids.first else { return nil }
        return substancesByID[id]
    }

    /// A magnitude measured in a registered substance's base unit.
    /// - Throws: ``SubstanceError/unknownSubstance(id:)`` if it is not registered.
    public func measure(_ magnitude: Double, of id: String) throws -> Measurement {
        try require(id).measure(magnitude)
    }
}

// MARK: - Manifest

/// One substance, as it appears in a content file.
///
/// ```json
/// {
///   "id": "apple",
///   "name": "Granny Smith",
///   "countable": true,
///   "measures": { "carton": 48, "bushel": 125 },
///   "bridges": ["150 g/apple"]
/// }
/// ```
public struct SubstanceSpec: Codable, Sendable, Equatable {
    /// Stable identifier, used as the base unit's symbol.
    public var id: String
    /// Human-readable name. Defaults to ``id``.
    public var name: String?
    /// Whether this substance is counted in discrete items. Defaults to `false`.
    public var countable: Bool?
    /// Derived measures, as a bare name to the number of base units it holds —
    /// `["carton": 48]` means one `apple.carton` is 48 `apple`.
    public var measures: [String: Double]?
    /// Rates out of this substance's dimension, e.g. `"150 g/apple"`.
    public var bridges: [String]?

    public init(
        id: String,
        name: String? = nil,
        countable: Bool? = nil,
        measures: [String: Double]? = nil,
        bridges: [String]? = nil
    ) {
        self.id = id
        self.name = name
        self.countable = countable
        self.measures = measures
        self.bridges = bridges
    }
}

/// A decodable collection of substance definitions — the primary way to define substances.
///
/// ```swift
/// let manifest = try JSONDecoder().decode(SubstanceManifest.self, from: data)
/// let substances = try SubstanceRegistryBuilder().add(manifest).registry()
/// ```
public struct SubstanceManifest: Codable, Sendable, Equatable {
    public var substances: [SubstanceSpec]

    public init(substances: [SubstanceSpec]) {
        self.substances = substances
    }
}

// MARK: - Builder

/// Builds a ``SubstanceRegistry``, minting a dimension and units for each substance.
///
/// Defining a substance mints:
/// - a dimension, `Quantity.substance(id)`;
/// - a base unit whose symbol is the identifier, at coefficient 1;
/// - one unit per declared measure, symbol `"<id>.<measure>"`, at the given coefficient;
/// - for a countable substance, a bridge of `1 ea/<id>`.
///
/// Bridges are parsed only once every unit exists, so a bridge may refer to any substance
/// defined in the same builder, in any order.
public final class SubstanceRegistryBuilder {
    private let unitBuilder: RegistryBuilder
    private var specs: [SubstanceSpec] = []
    private var seen: Set<String> = []

    /// - Parameter units: A unit registry builder to mint into. Defaults to a fresh one, which
    ///   already contains every unit this package defines.
    public init(units: RegistryBuilder = RegistryBuilder()) {
        unitBuilder = units
    }

    /// Define a substance programmatically.
    ///
    /// - Parameters:
    ///   - id: Stable identifier; also the base unit's symbol.
    ///   - name: Human-readable name. Defaults to `id`.
    ///   - countable: Whether the substance is counted in discrete items.
    ///   - measures: Derived measures as name to base-unit count, e.g. `["carton": 48]`.
    ///   - bridges: Rates out of this substance, e.g. `["150 g/apple"]`.
    @discardableResult
    public func define(
        _ id: String,
        name: String? = nil,
        countable: Bool = false,
        measures: [String: Double] = [:],
        bridges: [String] = []
    ) throws -> SubstanceRegistryBuilder {
        try add(SubstanceSpec(
            id: id,
            name: name,
            countable: countable,
            measures: measures.isEmpty ? nil : measures,
            bridges: bridges.isEmpty ? nil : bridges
        ))
    }

    /// Define one substance from a spec.
    @discardableResult
    public func add(_ spec: SubstanceSpec) throws -> SubstanceRegistryBuilder {
        guard seen.insert(spec.id).inserted else {
            throw SubstanceError.duplicateSubstance(id: spec.id)
        }
        specs.append(spec)
        return self
    }

    /// Define every substance in a manifest.
    @discardableResult
    public func add(_ manifest: SubstanceManifest) throws -> SubstanceRegistryBuilder {
        for spec in manifest.substances {
            try add(spec)
        }
        return self
    }

    /// Mint the units, parse the bridges, and build the registry.
    ///
    /// Two passes: every unit is registered first, so that bridge expressions can reference
    /// units belonging to substances defined later in the same builder.
    //# ai:invariant: two passes. Every unit is minted before any bridge is parsed, so a bridge may reference a substance defined later in the same builder.
    public func registry() throws -> SubstanceRegistry {
        // Pass 1 — mint a dimension and units for every substance. Units cannot be resolved
        // yet, so only the measure names are carried forward.
        var measureNames: [String: [String]] = [:]

        for spec in specs {
            let dimension = Quantity.substance(spec.id)
            try unitBuilder.addUnit(name: spec.id, symbol: spec.id, dimension: [dimension: 1])

            var names: [String] = []
            for (measureName, coefficient) in (spec.measures ?? [:]).sorted(by: { $0.key < $1.key }) {
                guard measureName != spec.id, !names.contains(measureName) else {
                    throw SubstanceError.duplicateMeasure(substance: spec.id, measure: measureName)
                }
                try unitBuilder.addUnit(
                    name: "\(spec.id).\(measureName)",
                    symbol: "\(spec.id).\(measureName)",
                    dimension: [dimension: 1],
                    coefficient: coefficient
                )
                names.append(measureName)
            }
            measureNames[spec.id] = names
        }

        let unitRegistry = unitBuilder.registry()

        // Pass 2 — resolve units against the finished registry and parse bridges.
        var substances: [String: Substance] = [:]

        for spec in specs {
            let dimension = Quantity.substance(spec.id)
            let base = try Unit(fromSymbol: spec.id, registry: unitRegistry)

            var measureUnits: [String: Unit] = [:]
            for measureName in measureNames[spec.id] ?? [] {
                measureUnits[measureName] = try Unit(
                    fromSymbol: "\(spec.id).\(measureName)",
                    registry: unitRegistry
                )
            }

            let countable = spec.countable ?? false
            var expressions = spec.bridges ?? []
            if countable {
                expressions.append("1 ea/\(spec.id)")
            }

            let bridges = try expressions.map { expression in
                try Self.parseBridge(
                    expression,
                    substance: spec.id,
                    dimension: dimension,
                    registry: unitRegistry
                )
            }

            substances[spec.id] = Substance(
                id: spec.id,
                name: spec.name ?? spec.id,
                dimension: dimension,
                base: base,
                measures: measureUnits,
                bridges: bridges,
                isCountable: countable
            )
        }

        return SubstanceRegistry(units: unitRegistry, substances: substances)
    }

    /// Parse a bridge expression and normalize it to a rate *per* the substance.
    ///
    /// A bridge is applied by multiplication, so the substance must sit at exponent -1:
    /// `288 apple * 150 g/apple` cancels to grams. An expression written the other way up
    /// (`apple/g`) is inverted rather than rejected.
    //# ai:invariant: a bridge names its own substance at exponent -1, so that applying it by multiplication cancels the substance. An expression written at +1 is inverted on the way in; any other exponent is rejected. The rate must be finite and non-zero, so that it can always be inverted.
    private static func parseBridge(
        _ expression: String,
        substance id: String,
        dimension: Quantity,
        registry: Registry
    ) throws -> Measurement {
        guard let measurement = Measurement(expression, registry: registry) else {
            throw SubstanceError.unparsableBridge(substance: id, expression: expression)
        }

        guard measurement.value.isFinite, measurement.value != 0 else {
            throw SubstanceError.malformedBridge(
                substance: id,
                expression: expression,
                reason: "has a zero or non-finite rate; a bridge must be invertible"
            )
        }

        guard let exponent = measurement.unit.dimension[dimension] else {
            throw SubstanceError.malformedBridge(
                substance: id,
                expression: expression,
                reason: "does not mention '\(id)'; a bridge must be a rate per \(id), e.g. '150 g/\(id)'"
            )
        }

        switch exponent {
        case -1:
            return measurement
        case 1:
            // Written the other way up; invert it.
            return measurement.pow(-1)
        default:
            throw SubstanceError.malformedBridge(
                substance: id,
                expression: expression,
                reason: "mentions '\(id)' at exponent \(exponent); a bridge must be linear in \(id)"
            )
        }
    }
}

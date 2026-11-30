/// A dimension of measurement. These may be combined to form composite dimensions and measurements.
///
/// `Quantity` is `RawRepresentable` rather than an enum so that callers can define their own
/// dimensions without modifying this package. Add one with a static extension:
///
/// ```swift
/// extension Quantity {
///     static let money = Quantity(rawValue: "Money")
/// }
/// ```
///
/// Equality and hashing are based on `rawValue`, so each distinct dimension needs a unique
/// raw string. Because the namespace is global across every module that links this package,
/// two modules that independently pick the same raw value are treated as the *same* dimension
/// and silently cancel against one another. Prefix custom raw values to avoid collisions —
/// e.g. `"Acme.Money"` rather than `"Money"`.
//# ai:section: "Dimensions"
//# ai:warn: the rawValue namespace is global across every linked module; two modules choosing the same raw string get the SAME dimension and cancel silently.
//# ai:requires: prefix custom raw values, e.g. "Acme.Money". "Substance." is reserved.
public struct Quantity: RawRepresentable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    // Base ISQ quantities: https://en.wikipedia.org/wiki/International_System_of_Quantities#Base_quantities

    /// The SI "amount of substance" dimension, measured in moles.
    ///
    /// This is the *chemical* amount. For counting discrete items, use ``count``, and for
    /// quantities of a named material use a `Substance`, which carries a dimension of its own.
    public static let amountOfSubstance = Quantity(rawValue: "AmountOfSubstance")
    public static let current = Quantity(rawValue: "Current")
    public static let length = Quantity(rawValue: "Length")
    public static let mass = Quantity(rawValue: "Mass")
    public static let temperature = Quantity(rawValue: "Temperature")
    public static let time = Quantity(rawValue: "Time")
    public static let luminousIntensity = Quantity(rawValue: "LuminousIntensity")

    // Extended SI Units: https://en.wikipedia.org/wiki/Non-SI_units_mentioned_in_the_SI
    public static let angle = Quantity(rawValue: "Angle")
    public static let data = Quantity(rawValue: "Data")

    /// A count of discrete, interchangeable items: `each`, `pair`, `dozen`, `gross`.
    ///
    /// Deliberately separate from ``amountOfSubstance`` so that counting a thing never cancels
    /// against a chemical quantity, and so that ordinary inventory arithmetic never carries
    /// Avogadro-scale coefficients.
    ///
    /// A count on this dimension is *substance-free* — it says how many, not of what. A count of
    /// a specific material is a measurement in that `Substance`'s own base unit, which converts
    /// to `each` through the substance's bridge rates.
    public static let count = Quantity(rawValue: "Count")

    /// The dimension reserved for a `Substance` with the given identifier.
    ///
    /// Each substance occupies a dimension of its own, so apples and persons cannot cancel,
    /// mix, or be added together. The `Substance.` prefix namespaces these away from the
    /// base quantities and from any dimension a caller defines directly.
    public static func substance(_ id: String) -> Quantity {
        Quantity(rawValue: "Substance.\(id)")
    }

    /// The substance identifier this dimension stands for, or `nil` if it is not a substance
    /// dimension.
    public var substanceID: String? {
        rawValue.hasPrefix(Self.substancePrefix)
            ? String(rawValue.dropFirst(Self.substancePrefix.count))
            : nil
    }

    static let substancePrefix = "Substance."
}

// MARK: - CustomStringConvertible

extension Quantity: CustomStringConvertible {
    // Preserve the enum's behavior: interpolating a Quantity yields its raw value
    // (e.g. "Length"), not the synthesized struct description.
    public var description: String { rawValue }
}

# Units — architecture and working directives

Swift package for measurements: a numeric value with a unit of measure, convertible across any
permutation of units. A fork of [NeedleInAJayStack/Units](https://github.com/NeedleInAJayStack/Units),
published as `wildthink/Units`.

Read this before changing code. It records what the types guarantee and which edits break things
in ways the compiler will not catch.

---

## Reading this codebase

This repo is indexed by **code-monkey** (`.code-monkey/`). Use it instead of `cat`/`grep` on
`.swift` files — it returns declarations at a chosen level of detail and bodies only on request.

```bash
code-monkey doctor                      # index freshness; run `code-monkey index` if stale
code-monkey query --recipe sections     # the architecture map, from ai:section directives
code-monkey query --recipe invariants    # the constraints below, as the code states them
code-monkey code Measurement -L2        # signatures without bodies
code-monkey calls Measurement --summary  # blast radius before an edit
```

`Package.swift` is outside the indexed `sources`, so read that one directly. Use `rg` for text
*inside* bodies (string literals, numeric constants) — the index stores bodies as byte offsets,
not text.

---

## Layout

| Path | Role |
|---|---|
| `Unit/Unit.swift` | `Unit`: the public face of a unit. Wraps a private `UnitType` enum — `none`, `defined`, or `composite`. Multiplication, division, exponentiation, dimensional comparison, `Codable`. |
| `Unit/DefinedUnit.swift` | One concrete unit: name, symbol, dimension, `coefficient`, `constant`. Internal. |
| `Unit/DefaultUnits.swift` | Every unit the package ships, as `DefinedUnit` values. |
| `Unit/Unit+DefaultUnits.swift` | Static `Unit` accessors (`.meter`, `.each`) over those definitions. |
| `Unit/Equations.swift` | Serializing and parsing composite symbols like `kg*m/s^2`. |
| `Quantity.swift` | `Quantity`: a dimension. `RawRepresentable` over `String`, so callers can add their own. |
| `Registry.swift` | Symbol and name lookup. `Registry.default` holds the shipped units. |
| `RegistryBuilder.swift` | Builds a `Registry`; the only way to add custom units. |
| `Measurement/Measurement.swift` | `Measurement`: value plus unit, and all arithmetic. |
| `Measurement/Percent+Measurement.swift` | `Percent`, a `Numeric` scalar with `%` semantics. |
| `Measurement/Formatter.swift` | `formatted(...)` precision control. |
| `Parser.swift` | Hand-written scanner for measurement and expression strings. |
| `Expression.swift` | `Expression`: arithmetic over measurements, as a mutable linked list. |
| `Substance/Substance.swift` | `Substance`: a named material occupying a dimension of its own. |
| `Substance/SubstanceRegistry.swift` | Substance registry, `Decodable` manifest, and builder. |
| `Substance/BridgedConversion.swift` | Conversion *across* dimensions via substance bridge rates. |
| `Substance/Inventory.swift` | `Inventory`: one quantity per substance. |
| `Sources/CLI/` | The `unit` executable. Not part of the library's API. |

Two test targets: `UnitsTests` (behaviour) and `PerformanceTests` (XCTest measure blocks, no
baselines committed).

---

## The model

**A dimension is a string.** `Quantity` wraps a raw `String` and is compared by it alone. The
namespace is global across every module linked into a program, so two modules choosing
`"Money"` independently get *the same* dimension and silently cancel against each other. Custom
raw values must be prefixed (`"Acme.Money"`). Substances use the reserved `Substance.` prefix.

**A unit is either nothing, one definition, or a bag of definitions with exponents.** Composite
units carry `[DefinedUnit: Int]`. Multiplication merges those dictionaries and **drops zero
exponents**, collapsing to `Unit.none` when empty — which is what makes units cancel exactly.

**Conversion is affine, not scalar.** `DefinedUnit` has both `coefficient` and `constant`, and
`toBaseUnit` computes `number * coefficient + constant`. Celsius and Fahrenheit rely on
`constant`. Two consequences:

- A composite unit containing any sub-unit with a non-zero `constant` **throws** on conversion
  (`UnitError.invalidCompositeUnit`). `°C/s` is not convertible, by design.
- Anything proportional to a measurement — an error bar, a tolerance, a rate — scales by
  `coefficient` only and must **not** be routed through `convert(to:)`.

**Addition is dimensional; multiplication is not.** `+` and `-` throw unless both sides share a
dimension, and the result keeps the left operand's unit. `*` and `/` never throw and freely
produce new dimensions.

**A substance is a dimension.** Rather than a wrapper type, each `Substance` mints
`Quantity.substance(id)` plus a base unit whose symbol is the identifier. Apples and people
therefore cannot be added or cancelled — the existing dimensional analysis does the work. Units
*within* one substance (`apple`, `apple.carton`) share its dimension and convert freely.
Crossing out of a substance is a **bridge**: a rate with the substance at exponent -1
(`150 g/apple`), applied by multiplication so the substance cancels. The same mechanism
expresses pack weight, density, and molar mass.

---

## Invariants

These are stated as `//# ai:invariant` directives at the declarations that must preserve them;
`code-monkey query --recipe invariants` lists them. In summary:

1. **Unit symbols may not contain `*`, `/`, `^`, or spaces, and may not be empty.** Composite
   symbols are parsed by splitting on those characters, so a symbol containing one is
   unparseable. `DefinedUnit.init` enforces it.
2. **Symbols and names are unique within a registry.** Both collisions throw.
3. **Zero exponents never survive in a composite unit.** `Unit.*` and `Unit.dimension` filter
   them, and an empty result becomes `Unit.none`. Cancellation depends on this.
4. **`Unit.none` serializes as `"none"`**, which is not a registry entry — it is special-cased
   on both sides of coding. Do not add a unit with that symbol.
5. **A bridge names its own substance at exponent -1.** `+1` is inverted on the way in; any other
   exponent is rejected. The rate must be finite and non-zero so it can be inverted.
6. **An `Inventory` holds at most one measurement per substance**, in a unit of that substance,
   and never a holding of exactly zero.

---

## Directives

**Adding a default unit touches four files.** `DefaultUnits.swift` (the definition),
`Unit+DefaultUnits.swift` (the static accessor), `RegistryBuilder.swift` (registration in
`defaultUnits`), and `Tests/UnitsTests/DefinitionTests.swift` (a round-trip assertion). The
header comment in `DefaultUnits.swift` says the same. A unit missing from `RegistryBuilder` is
unreachable by symbol and will not parse.

**Assert physics, not arithmetic.** `DefinitionTests` previously asserted a unit's coefficient
against itself on both sides of the comparison, which held for any value and hid a 36×
error in `particle`. A definition test must state the real-world relationship — "one mole is
6.02214076e23 particles" — not re-derive the constant under test.

**README samples are executable.** `Tests/UnitsTests/READMETests.swift` mirrors every sample in
the "Substances and Inventory" section and asserts the exact printed output. Change a sample,
change that test. Never put `XCTUnwrap` or other test-only API in a README sample.

**No backward compatibility is maintained.** Consolidate and rename when it improves the API.
Deprecated aliases are removed rather than kept. This is deliberate: see `Migration.md` for the
record of renames. Breaking changes do need a check of the clients in `CLIENTS.md`.

**Run the whole suite.** `swift test`. The package is small and fast (~200 tests in under a
second); there is no reason to run a subset only.

**`clip`/`move`/`rename` re-index automatically; manual edits do not.** After editing a Swift
file by any other means, run `code-monkey index` or later byte-offset writes will splice into
the wrong place.

---

## Traps

- **`Measurement.init?(_:registry:)` once discarded its `registry` argument** and hardcoded
  `.default`. It is fixed, but the shape of that bug — a parameter named `_` in the signature —
  is worth recognizing: custom units then silently fail to parse, with `nil` as the only signal.
- **Parser requires spaces around operators** in expressions: `5m + 3m`, never `5m+3m`. A unit
  symbol is scanned as any run of characters that is not whitespace or a parenthesis, so `.` and
  `-` inside a symbol are accepted but an unspaced `+` is read as part of the symbol.
- **`Expression` is a reference type with mutable state.** `solve()` copies first;
  `computeAndDestroy()` flattens the list in place. Do not reuse an expression across threads.
- **`Percent` is not a `Measurement`.** It is a separate `Numeric`, and `+`/`-` with it mean
  "increase by", not "add". See the README's general rule.
- **Decoding a custom unit needs the registry in `userInfo`**, keyed by
  `Unit.registryUserInfoKey`. Without it, decoding falls back to `Registry.default` and fails on
  any custom symbol — including every substance unit, which is minted at runtime.

# Clients of Units

Who consumes this package, what they depend on, and what you may therefore break. Read this
before removing or renaming anything `public` — the package keeps no backward compatibility
(see `CLAUDE.md`), so this file is the only record of who feels it.

---

## Known clients

### OKOntology — `wildthink/OKOntology`

The one first-party consumer in this workspace. Declares the dependency as a **branch**, not a
version:

```swift
.package(url: "https://github.com/wildthink/Units", branch: "main"),
```

Two of its targets link the `Units` product: `Ontology` and (in the test/support target)
`OntologyApple`. That branch pin matters: **anything merged to `main` here reaches OKOntology on
its next dependency resolution, with no version gate.** There is no semver boundary to hide
behind.

What it actually uses, as of the substance work:

| API | Where |
|---|---|
| `Units.Measurement` aliased as `AnyMeasurement` | `Sources/Ontology/Types/Plan/Score.swift` |
| `Measurement.init(value:unit:)` | `Score.swift` — building and resetting scores |
| `Measurement.value`, `.unit` | `Score.swift` — arithmetic on a goal/value pair |
| `Measurement: Codable` | `Score.swift` — `decode(AnyMeasurement.self, forKey:)` |
| `import Units` | `Sources/Presentation/ScoreView.swift` |

That is the whole surface. It touches **no** unit definitions, no `Quantity` member, no
`Registry`, no `Expression`, no `Parser`, and nothing in the substance layer.

**OKOntology also uses `Foundation.Measurement`, which is a different type.**
`Sources/Ontology/Types/QuantitativeValue.swift` and `WeatherConditions.swift` import only
Foundation and use its generic `Measurement<UnitType>`; they are not clients of this package.
This is why `Score.swift` aliases ours as `AnyMeasurement` rather than naming it directly.

The coexistence is a live hazard for API design here: this package deliberately mirrors
Foundation's nomenclature (`Measurement`, `Unit`), so a new member added to our `Measurement`
that matches one of Foundation's can make an expression ambiguous in any file importing both —
and the error surfaces in the *client*, not here. Prefer names Foundation does not use, and
remember that a grep for `Measurement` across a client is not evidence of a dependency.

**Practical consequence:** `Measurement`'s stored properties, its `init(value:unit:)`, and its
`Codable` representation are the load-bearing API for this workspace. Changing the shape of any
of them — adding a non-defaulted initializer parameter, changing the coding keys, making `value`
non-public — breaks OKOntology. Almost everything else in this package can be reshaped freely.

The substance work (`Substance`, `Inventory`, the `Quantity.amount` → `amountOfSubstance`
rename, the removal of `SKU`/`Stock`/`Quantum`) was verified against OKOntology's sources and
touches nothing it uses.

### `ThirdParty/Units` — a second working copy

`LARP/ThirdParty/Units` is another clone of **this same repository** (`wildthink/Units`), not a
vendored snapshot with its own history. It sits at an older commit.

This is a trap rather than a client: edits made there are edits to the same project, on a stale
checkout, and will conflict. Work in `Packages/Units`. If a build resolves `Units` from that path
via a local package override, it is seeing older code than `main`.

---

## Upstream

This package is a fork of **`NeedleInAJayStack/Units`**, which is still where the README's badges
point. The relationship is live, not historical: commit `a03a0b4` merged upstream into this fork.

When you fix something that is not fork-specific, note it for upstream. Three such fixes landed
with the substance work and are candidates for a PR back:

- `Measurement.init?(_:registry:)` discarded its `registry` argument (`registry _:`) and
  hardcoded `.default`, so custom units could never be parsed from a string. This defeats the
  entire custom-registry feature for any caller parsing measurements, and reports failure only
  as `nil`.
- `DefaultUnits.particle` had coefficient `6.02214076e-23` — the Avogadro constant with a
  flipped exponent sign rather than its reciprocal — overstating a particle by ~36.3×.
  `DefinitionTests.testAmount` compared the same wrong constant against itself, so it held for
  any value.
- `RegistryBuilder.addUnit` called `fatalError` on a duplicate *name* while throwing on a
  duplicate *symbol*.

Fork-local work (the substance layer, `Inventory`, the `Quantity` renames) should **not** go
upstream as-is.

---

## The CLI as a client

`Sources/CLI` builds the `unit` executable and consumes the library like any other client, via
`Units.Expression`, `Units.Unit`, and `Registry.default`. It is the one in-repo consumer, so it
is the cheapest place to notice that a public API has become awkward to call.

It is **not** part of the library's API. Breaking `CLI` is a local fix, not a client break —
but it does have to keep compiling, since `swift build` builds it.

---

## Checking a breaking change

Before removing or renaming public API:

```bash
# 1. What inside this package depends on it?
code-monkey calls <decl_id> --summary

# 2. Which client files actually import us? (NOT a bare grep for the symbol —
#    Foundation has its own Measurement and Unit, so that over-reports badly.)
rg -l 'import Units' ../OKOntology/Sources ../OKOntology/Tests

# 3. Then look for the symbol in those files only.
rg -n '<symbol>' $(rg -l 'import Units' ../OKOntology/Sources)

# 4. Does anything else in the workspace depend on us?
rg -l --glob 'Package.swift' 'wildthink/Units' ~/dev/LARP
```

Step 4 is how `OKOntology` was found; rerun it rather than trusting this list, since a new
package in the workspace can pick up the dependency at any time and nothing here will change to
say so.

If a client does depend on what you are changing, fix the client in the same session — the branch
pin means there is no window in which the two can disagree.

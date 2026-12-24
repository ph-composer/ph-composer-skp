# Coding standards

`make lint` and `make ci` hold the mechanical rules, and each failure says how to fix it, so they are not
listed here. The rules live in `.rubocop.yml`, `eslint.config.mjs`, `pyproject.toml`, `tools/lint_architecture.rb`,
`tools/lint_css.js`, `tools/panel_manifest.js` and `tools/lint_docs.py`. This page holds what no check can decide.
Use [project terminology](UBIQUITOUS_LANGUAGE.md) in code and UI text.

## Layering

[EXTENSIBILITY.md](EXTENSIBILITY.md) governs the contributor boundaries. Built-in features use the same public
contracts as an outside contributor.

- Ruby owns Model state, transactions and domain calculations. JavaScript renders domain values and routes
  public operations. Python reads the detached export contract and produces HBJSON. Exporters read HBJSON and
  the export options.
- Keep pure Ruby domain behavior apart from the SketchUp adapters, so it runs without the host.

### Pure vs host path classifiers

A file's name says what it may reach, and the linters read it from there. New files use these names; an older
file takes one when it is edited.

- **Ruby features:** host code is `host/*.rb`, `*_host.rb`, `*_tool.rb`, `*_menu.rb` or `menu.rb`. Pure code is
  `reads.rb`, `eligibility.rb`, `codes.rb`, `thermal.rb`, `schema.rb`, `*_pure.rb` or `pure/*.rb`.
- **Panel JavaScript:** `*.pure.js` (rules, math, formatting, state), `*.view.js` (drawing), `*.section.js`
  (registration), `*.dialog.js` (dialogs and bubbles) and `*.host.js` (the bridge).

## Ruby

- **Value objects at module boundaries.** Use `Data.define` for immutable values, plans and anything one module
  hands another. Use `Struct.new(keyword_init: true)` only when callers assign its fields. Keep JSON hashes at
  the persistence and transport edges. Default an optional `Data` field in `initialize`, so a missing required
  one fails at once, and derive copies with `.with`. A `Data` does not destructure, so find every reader before replacing a
  tuple.
- **`fetch` for a required key, `dig` for an optional path.** `[]` turns a missing key into a `nil` that surfaces
  three frames away.
- **Errors carry their taxonomy** (`core/errors.rb`): `UserError` for a message the panel shows, `CodedError` when
  a caller keys on the code, `InternalError` for the log.
- **Typed boundary files** (`Steepfile`) use inline RBS. Never place `#:` inside a one-line parenthesized
  expression, since Ruby reads it as a comment to the end of the line. Declare several instance variables in one
  `# @rbs!` block. Run `make rbs-generate` after changing an annotation.

### Ruby readability and contributor review

A contributor should be able to trace an operation from its entrypoint through validation, planning and
application, including a refusal, without reconstructing an undocumented data shape.

- **Name the representation:** `zone_reference`, `zone_path`, `space_record` and `face_ids` are different things.
  Reserve `sort` for ordering.
- **Keep consequential steps visible.** Separate resolution, validation, plan and proposal when combining them
  hides the order or the failure.
- **Make coupled mutable state explicit** in one feature-owned builder, apart from the completed result.
- **Find the callers before making a helper private,** module functions included. Extract a responsibility only
  when it reduces what those callers must know.

A finding cites the source, the contributor task made harder and the smallest adequate improvement. Existing debt
outside the change goes into a follow-up.

## JavaScript

- **Model nullable state in JSDoc and `types/*.d.ts`.** Do not fill a field early or add a null guard to satisfy
  the type checker: either can change what the panel draws.
- **Use `Array.prototype.forEach.call` on any DOM collection,** a stored one included. The lint sees only a direct
  `querySelectorAll(...).forEach`.
- **Sequenced statements do not share a line.** The lint reports this in new files only.
- **Panel files are found by glob, never by a list.** A file left off a list is a file that nothing verifies.

## Python

Use typed dataclasses for values passed between translation sections. Run the tools through `uv run`.

## Readability and public interfaces

- **Name the domain meaning.** Prefer `assigned_assembly_id` to `aid`, `item` or `value`.
- **Make units and identity visible.** Prefer `area_m2`. Convert units at declared boundaries.
- **Expose side effects.** A read does not repair records, write attributes or open dialogs.
- **Declare dependencies.** Do not reach into another feature's internals.
- **Document public contracts:** inputs, outputs, units, transaction ownership, failure and a small example.
- **Justify an abstraction by what the reader can stop knowing.** A little duplication beats a generic framework.
- **Distinguish failure states.** Absent, invalid, unsupported and unavailable data have different consequences.
- **Optimize measured bottlenecks,** on a representative Model, with the evidence recorded.

## Comments

A comment explains intent, domain assumptions, units and behavior the code cannot show. It states its own reason,
including any measured number the design depends on, with the host and Model size it was measured on. A rule too
long for a comment belongs in `context/`, and the comment names the file and section, for example
`context/CONTRACTS.md, "Retries"`. A measured host fact belongs in `SKETCHUP_HOST_BEHAVIOR.md`.

Shipped code and tests never cite planning documents or their identifiers, because planning moves when it is
archived. The [comment review skill](../.agents/skills/ph-composer-comment-review/SKILL.md) audits stale guidance.

## Tests

- **One focused test per stated behavior,** sized like its neighbors, named for what it proves.
- **Assert behavior directly.** A golden is for a registry or contract shape whose diff a reviewer wants to read.
- **A stub that deviates from the host says so in a comment** and names the fact in
  `context/SKETCHUP_HOST_BEHAVIOR.md`. Those places are where an offline pass can hide a host failure.

## Line and size limits

Method and class limits are review signals, not a reason to fragment a cohesive operation. A local exception says
why the longer unit is easier to understand. Break a long line at an argument or operator boundary. Do not weaken a
gate to pass a feature change.

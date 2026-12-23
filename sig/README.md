# Ruby type signatures (`sig/`)

Static RBS type signatures (`.rbs`) used by [Steep](../Steepfile) during development
(`make typecheck-ruby`). Nothing in `sig/` ships in `dist/ph_composer.rbz`, and `make test` stays
Bundler-free.

## Contents

| Path | Maintained by | Purpose |
| --- | --- | --- |
| [`sketchup.rbs`](sketchup.rbs) | Hand-maintained | SketchUp host API type stubs |
| [`foundation_stubs.rbs`](foundation_stubs.rbs) | Hand-maintained | Type stubs for non-pilot foundation modules; verified against live Ruby constants and methods by [`tests/ruby/rbs_steep_pilot_test.rb`](../tests/ruby/rbs_steep_pilot_test.rb) |
| `generated/` | Auto-generated | Generated from `# rbs_inline: enabled` annotations in the pilot files listed in [`Steepfile`](../Steepfile). Do not edit by hand. |

## Commands

```sh
make rbs-generate    # regenerate sig/generated/ after editing inline annotations
make typecheck-ruby  # check sig/generated/ freshness and run steep check
```

Commit updated files under `sig/generated/` alongside annotation changes. See
[coding standards](../context/CODING_STANDARDS.md) for the type-checking conventions.

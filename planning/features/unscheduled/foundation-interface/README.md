# Foundation interface

DATE: 2026-12-16
STATUS: Building. FI-U1 is released, FI-01, FI-02 and FI-02b merged; FI-03 implemented, host rows FI02 to FI05 owed. Ed gave the go for the build on 2026-12-16 ("Build them all"); every choice is in DECISIONS.md for him to veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#782](https://github.com/ph-composer/ph-composer-skp/issues/782)

A Building Segment gets up to three foundation interfaces: Heated basement, Slab on grade or Suspended
floor. PH-Composer works out the areas, perimeter, depth and U-values from the Model; the user can type over
any of them. They export to HBJSON, and through PHX to METr and WUFI-Passive.

## Read order

1. [PRD.md](PRD.md): the job, the screen, the values and how each is worked out, the checks.
2. [DECISIONS.md](DECISIONS.md): what was chosen for Ed, and what was rejected.
3. [PLAN.md](PLAN.md): evidence, record shape, export path, stages, tests and SketchUp rows.

## Stages

| Stage | Where | Scope | State |
| --- | --- | --- | --- |
| FI-U1 | PHX | Write foundations on the heated zone only | Merged 2026-12-16, [PHX#233](https://github.com/PH-Tools/PHX/pull/233), 1.61.22 |
| FI-01 | here | Feature, settings record, export and checks, with entered values | Merged 2026-12-16, [PR #832](https://github.com/ph-composer/ph-composer-skp/pull/832); host rows owed in the sweep packet |
| FI-02 | here | Values worked out from the Model | Merged, [PR #835](https://github.com/ph-composer/ph-composer-skp/pull/835), and FI-02b, [PR #837](https://github.com/ph-composer/ph-composer-skp/pull/837); row FI01 owed in the sweep packet |
| FI-03 | here | The Foundation section of the Segment settings, and the user guide | Implemented, [PR #839](https://github.com/ph-composer/ph-composer-skp/pull/839); rows FI02 to FI05 owed in the sweep packet |

[PR #809](https://github.com/ph-composer/ph-composer-skp/pull/809) moved the pin to the release that holds FI-U1.

## Related

- [#792](https://github.com/ph-composer/ph-composer-skp/issues/792), split walls at grade: it improves the
  depth with no change here (FI-D7).
- [#764](https://github.com/ph-composer/ph-composer-skp/issues/764), WUFI-Passive export.

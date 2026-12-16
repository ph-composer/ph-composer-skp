# Foundation interface

DATE: 2026-12-16
STATUS: Scoped. Ready to build in four stages; none started. Ed gave the go for the build on 2026-12-16 ("Build them all"); every choice is in DECISIONS.md for him to veto.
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
| FI-U1 | PHX | Write foundations on the heated zone only | Not started |
| FI-01 | here | Feature, settings record, export and checks, with entered values | Not started |
| FI-02 | here | Values worked out from the Model | Not started |
| FI-03 | here | The Foundation section of the Segment settings, and the user guide | Not started |

FI-01 to FI-03 do not wait for FI-U1. The pin moves when it is released.

## Related

- [#792](https://github.com/ph-composer/ph-composer-skp/issues/792), split walls at grade: it improves the
  depth with no change here (FI-D7).
- [#764](https://github.com/ph-composer/ph-composer-skp/issues/764), WUFI-Passive export.

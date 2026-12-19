# Foundation interface

DATE: 2026-12-19
STATUS: Complete and archived. FI-U1 released (PHX 1.61.22), FI-01 through FI-03 merged, PHX 1.61.29 vendored (`PH-Tools/PHX#250`), and native acceptance cases FI01 to FI05 passed in SketchUp 26.1.188 and live METr v1.98/2.75 ([evidence](../../native-acceptance/evidence/foundation-interface-2026-12-19.md)).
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
| FI-01 | here | Feature, settings record, export and checks, with entered values | Merged 2026-12-16, [PR #832](https://github.com/ph-composer/ph-composer-skp/pull/832); FI01 passed 2026-12-19 |
| FI-02 | here | Values worked out from the Model | Merged, [PR #835](https://github.com/ph-composer/ph-composer-skp/pull/835), and FI-02b, [PR #837](https://github.com/ph-composer/ph-composer-skp/pull/837); FI01 (including bare 200-Zone timing) passed 2026-12-19 |
| FI-03 | here | The Foundation section of the Segment settings, and the user guide | Merged, [PR #839](https://github.com/ph-composer/ph-composer-skp/pull/839); FI02 to FI05 passed 2026-12-19 (FI05 after vendoring PHX 1.61.29 for `PH-Tools/PHX#250`) |

[PR #809](https://github.com/ph-composer/ph-composer-skp/pull/809) moved the pin to the release that holds FI-U1. FI05 Run 1 caught that PHX 1.61.28 emitted legacy `idZrel: 1` and `{sel, val, iV}` dicts instead of native METr ArDF lists; vendoring PHX 1.61.29 (`d94fce2a8a68`) resolved it and FI05 Run 2 passed with 0 errors in live METr v1.98/2.75.

## Related

- [#792](https://github.com/ph-composer/ph-composer-skp/issues/792), split walls at grade: it improves the
  depth with no change here (FI-D7).
- [#764](https://github.com/ph-composer/ph-composer-skp/issues/764), WUFI-Passive export.

# Split walls at grade

DATE: 2026-12-16
STATUS: GS-01 to GS-04 merged; host rows GS00, GS01's Undo label and GS04 to GS07 owed. Follow-up closed: [#856](https://github.com/ph-composer/ph-composer-skp/issues/856). Ed gave the go for the build on 2026-12-16 ("Build them all"); every choice is in DECISIONS.md for him to veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#792](https://github.com/ph-composer/ph-composer-skp/issues/792)

The user types a grade height, or selects a grade surface they drew. PH-Composer cuts every exterior wall the
grade crosses, sets the part below to Ground and the part above to Outdoors, and gives each piece its own Face id,
in one Undo step. Walls on an open areaway can be left out. Running it again moves the line.

## Read order

1. [PRD.md](PRD.md): the job, the screen, the rules, the walls left whole.
2. [DECISIONS.md](DECISIONS.md): what was chosen for Ed, and what was rejected.
3. [PLAN.md](PLAN.md): evidence, records, operations, geometry, stages, tests and SketchUp rows.

## Stages

| Stage | Scope | Needs SketchUp to merge | State |
| --- | --- | --- | --- |
| GS-01 | Grade heights, wall lines and the plan query. Reads only | No; host row GS00 owed | Built, [PR #845](https://github.com/ph-composer/ph-composer-skp/pull/845) |
| GS-02 | The action: cut, set boundaries, keep windows on their piece, exempt walls | No (GS-D34); GS01 to GS03 passed, GS04 owed | Built, [PR #848](https://github.com/ph-composer/ph-composer-skp/pull/848) |
| GS-03 | Run again after the grade changes | No (GS-D45); host row GS05 owed | Built, [PR #850](https://github.com/ph-composer/ph-composer-skp/pull/850) |
| GS-04 | The dialog, the lines in the viewport and the user guide | No (GS-D53); host rows GS06, GS07 owed | Built, [PR #852](https://github.com/ph-composer/ph-composer-skp/pull/852) |

## Related

- [#782](https://github.com/ph-composer/ph-composer-skp/issues/782), [foundation interface](../../../archive/foundation-interface/README.md):
  it reads the result as Ground Wall area. Nothing more is needed (GS-D13).

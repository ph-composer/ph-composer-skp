# Opaque wall elements: doors and through-wall equipment

DATE: 2026-12-16
STATUS: Complete 2027-01-01 and archived. OE-01 to OE-03 merged 2026-12-24; #1122 fixed in PR #1123; host rows OE01 to OE05 pass ([evidence](../../native-acceptance/evidence/opaque-wall-elements-2027-01-01.md))
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#786](https://github.com/ph-composer/ph-composer-skp/issues/786)

Each element of a Window Type gains **Export as**: Window, Opaque door, Through-wall equipment or Opaque panel. An
opaque one takes its U-value from the frame and panel or as a rated value, keeps the same installation edges, and
exports as its own opaque component, taken out of the host Wall's area.

## Read order

1. [RESEARCH.md](RESEARCH.md): what was found, and the five questions.
2. [Mockup](mockups/README.md): the choices, clickable.
3. [PRD.md](PRD.md): the job, the screens, the values, the checks.
4. [DECISIONS.md](DECISIONS.md): what was chosen for Ed, and what was rejected.
5. [PLAN.md](PLAN.md): evidence, record shape, export path, stages, tests and SketchUp rows.

## Stages

| Stage | Where | Scope | State |
| --- | --- | --- | --- |
| OE-U1 | honeybee-ph | An exterior door flag on a Honeybee Door | Merged 2026-12-16, [honeybee_ph#164](https://github.com/PH-Tools/honeybee_ph/pull/164), 1.33.85 |
| OE-U2 | PHX | Read Honeybee Doors as opaque components; write the flag | Merged 2026-12-22, [PHX#345](https://github.com/PH-Tools/PHX/pull/345), after the METr check of its areas, U-values and Exterior door box |
| OE-01 | here | The Door export section, install edges as thermal bridges; the pins came with [PR #942](https://github.com/ph-composer/ph-composer-skp/pull/942) | Merged 2026-12-24, [PR #973](https://github.com/ph-composer/ph-composer-skp/pull/973). PHX 2.1.3 reads the Door |
| OE-02 | here | Export as: record, operations, geometry, export rows, checks | Merged 2026-12-24, [PR #975](https://github.com/ph-composer/ph-composer-skp/pull/975), API 1.192 |
| OE-03 | here | The panel and the user guide | Merged 2026-12-24, [PR #982](https://github.com/ph-composer/ph-composer-skp/pull/982). No API change |
| OE-04 | here | SketchUp 2027 viewport repaint after Window definition rewrite and Undo/Redo ([#1122](https://github.com/ph-composer/ph-composer-skp/issues/1122)) | Merged 2027-01-01, [PR #1123](https://github.com/ph-composer/ph-composer-skp/pull/1123); `OE01` to `OE05` passed ([evidence](../../native-acceptance/evidence/opaque-wall-elements-2027-01-01.md)) |

## Depends on

- Done: [#777](https://github.com/ph-composer/ph-composer-skp/issues/777)
  ([PR #800](https://github.com/ph-composer/ph-composer-skp/pull/800), merged 2026-12-17): a door's sill lies on its
  Wall's bottom edge. OE-01 must use that PR's fit and inset for Doors too.
- [#793](https://github.com/ph-composer/ph-composer-skp/issues/793), place many and move: opaque elements get it
  with no extra work, in either order.

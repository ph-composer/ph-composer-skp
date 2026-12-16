# CAD underlays

DATE: 2026-12-16
STATUS: Scoped. Ready to build in five stages, the first a measurement in SketchUp; none started. Ed gave the go for the build on 2026-12-16 ("Build them all"); every choice is in DECISIONS.md for him to veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#798](https://github.com/ph-composer/ph-composer-skp/issues/798)

The user imports a DXF or DWG drawing and picks two points on it. PH-Composer scales it and stands it at a floor height
or on an upright plane, as a locked, tagged Group. It can then be checked against the grid lines. No PH-Composer scan or
export looks inside it.

## Read order

1. [PRD.md](PRD.md): the job, the steps, the rules, the checks.
2. [DECISIONS.md](DECISIONS.md): what was chosen for Ed, and what was rejected.
3. [PLAN.md](PLAN.md): evidence, records, the skip, stages, tests and SketchUp rows.

## Stages

| Stage | Scope | Needs SketchUp to merge | State |
| --- | --- | --- | --- |
| CU-S1 | Measure the importer on macOS. No product code | Yes: it is the measurement | Not started |
| CU-01 | The underlay mark, the skip in every scan and export, the two-point fit and the grid check as pure Ruby | No | Not started; needs #789 |
| CU-02 | Import, place, place again and remove, as actions | Yes: CU01, CU02 | Not started; needs CU-S1 and CU-01 |
| CU-03 | The Underlays dialog, the point tool and the user guide | Yes: CU03 to CU05 | Not started; needs CU-02 |
| CU-04 | Grid lines, height lines and the check | Yes: CU06 | Not started; needs CU-03 |

## Related

- [#789](https://github.com/ph-composer/ph-composer-skp/issues/789), scans skip Groups with no PH-Composer records. It comes
  first and covers any drawing, however it was imported. This packet adds a mark that stops a scan at the Group itself
  (CU-D9).
- [#792](https://github.com/ph-composer/ph-composer-skp/issues/792), [split walls at grade](../grade-split/README.md), reads a
  grade surface the user drew. An underlay is never one.

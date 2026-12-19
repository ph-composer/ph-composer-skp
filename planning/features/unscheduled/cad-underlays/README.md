# CAD underlays

DATE: 2026-12-16
STATUS: In progress. See [stage results](README.md#stages).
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
| CU-S1 | Measure the importer on macOS. No product code | Yes: it is the measurement | Route A verified |
| CU-01 | The underlay mark, the skip in every scan and export, the two-point fit and the grid check as pure Ruby | No | Implemented on branch |
| CU-02 | Import, place, place again and remove, as actions | Yes: CU01, CU02 | In progress |
| CU-03 | The Underlays dialog, the point tool and the user guide | Yes: CU03 to CU05 | Not started; needs CU-02 |
| CU-04 | Grid lines, height lines and the check | Yes: CU06 | Not started; needs CU-03 |

## Related

- [#789](https://github.com/ph-composer/ph-composer-skp/issues/789), scans skip Groups with no PH-Composer records. It comes
  first and covers any drawing, however it was imported. This packet adds a mark that stops a scan at the Group itself
  (CU-D9).
- [#792](https://github.com/ph-composer/ph-composer-skp/issues/792), [split walls at grade](../grade-split/README.md), reads a
  grade surface the user drew. An underlay is never one.


## Importer measurement

CU-S1 selected Route A on SketchUp 26.1.188 for macOS. See [CAD import](../../../../context/SKETCHUP_HOST_BEHAVIOR.md#cad-import)
for the fixture, results and source path precaution. The DWG was a SketchUp export of the test scene.
Native snapping with the Building Group open and closed remains in CU05.

## CU-01 verification

API 1.178. The focused underlay suite passed (43 tests, 2,307 assertions). The GPT-6.3-Astra
review led to explicit rollback targets in combined scopes, a foreign-record check on owner
removal, additional scan guards, path rejection and exact tolerance checks. The first full
gate found an outdated hostkit registration list. After updating it, `make hostkit-test`
and `make ci` passed. Grid offsets use unrounded distances within each 1 mm group.

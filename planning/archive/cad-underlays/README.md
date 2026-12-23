# CAD underlays

DATE: 2026-12-16
STATUS: Implemented. The CU02 investigation closed with [#912](https://github.com/ph-composer/ph-composer-skp/issues/912). Excluding CAD by tag follows in [#949](https://github.com/ph-composer/ph-composer-skp/issues/949). See [stage results](README.md#stages).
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
| CU-01 | The underlay mark, the skip in every scan and export, the two-point fit and the grid check as pure Ruby | No | Implemented |
| CU-02 | Import, place, place again and remove, as actions | CU01 passed. CU02 moved to [#912](https://github.com/ph-composer/ph-composer-skp/issues/912) | Implemented |
| CU-03 | The Underlays dialog, the point tool and the user guide | CU03 to CU05 passed | Implemented |
| CU-04 | Grid lines, height lines and the check | CU06 passed | Implemented |

## Branch closeout

Implemented on `codex/798-cad-underlays` through 9c6e4eb2. The
[contract](../../../context/CONTRACTS.md#underlays), [user guide](../../../docs/PRODUCT.md#bring-in-cad-drawings)
and [agent operations](../../../docs/AGENT_GUIDE.md#cad-underlays) describe the delivered behavior.
No merge, release or platform support change is recorded here.

### Native acceptance on 2026-12-19

[SketchUp 26.1.188 results](../../native-acceptance/evidence/cad-underlays-2026-12-19.md)
on branch commit `9877bb9371ac`, build `c64330289df1`, cover all six cases.
CU01 and CU03 through CU06 passed. With a marked drawing containing 100,000 Edges,
median Make Zone time rose 15.2% and 10.9% in two series against a 10% limit.
On 2026-12-19 Ed accepted the CAD feature for #798 and moved the Make Zone
investigation to [#912](https://github.com/ph-composer/ph-composer-skp/issues/912).
The [native ledger](../../native-acceptance/results.jsonl) retains the failed CU02 result.
That timing limit no longer blocks #798. The follow-up ran on 2026-12-23. CU02
exceeded the limit again. See the [findings](../../native-acceptance/evidence/make-zone-timing-2026-12-23.md).

The original package matched all 1,043 installed entries. A fresh process loaded
the same build and commit. The evidence includes the package hash, host readback
and timing methods.

Two cases outside these six checks are interruption of a partly picked pair by a
suspended tool and closing the entire PH-Composer window during a pick or Locate. Use Escape
to stop a pick and change selection to clear a highlight. Closing the Underlays dialog itself
releases its tools. Any outside edit can mark checks out of date, since underlays have no
internal observers.

## Related

- [#789](https://github.com/ph-composer/ph-composer-skp/issues/789), scans skip Groups with no PH-Composer records. It comes
  first and covers any drawing, however it was imported. This packet adds a mark that stops a scan at the Group itself
  (CU-D9).
- [#792](https://github.com/ph-composer/ph-composer-skp/issues/792), [split walls at grade](../../features/unscheduled/grade-split/README.md), reads a
  grade surface the user drew. An underlay is never one.


## Importer measurement

CU-S1 selected Route A on SketchUp 26.1.188 for macOS. See [CAD import](../../../context/SKETCHUP_HOST_BEHAVIOR.md#cad-import)
for the fixture, results and source path precaution. The DWG was a SketchUp export of the test scene.
Native snapping with the Building Group open and closed remains in CU05.

## CU-01 verification

API 1.178. The focused underlay suite passed (43 tests, 2,307 assertions). The GPT-6.3-Astra
review led to explicit rollback targets in combined scopes, a foreign-record check on owner
removal, additional scan guards, path rejection and exact tolerance checks. The first full
gate found an outdated hostkit registration list. After updating it, `make hostkit-test`
and `make ci` passed. Grid offsets use unrounded distances within each 1 mm group.

## CU-02 verification

API 1.179. The 65 underlay tests (2,618 assertions), fixtures, ledger and `make ci` passed.
GPT-6.3-Astra review led to guards for stale tags, rollback scope, paged reads, reused blocks,
proposal digests, file approval and failure messages. Remove leaves unused definitions for Purge Unused.

Development probes, SketchUp 26.1.188 macOS, before the branch acceptance run.

- CU01, build f91e20f7e32e. The bridge supplied a synthetic file approval to Dispatch. DXF and DWG
  import, placement of a plan and two opposite upright drawings, Undo and Redo of placement,
  save and reopen retained locks, tags and targets at 9.144 m in either direction and height 3.2 m.
  On build 6e739bc04189 the matched performance runs below used the same input fixture.
  After review, the revised build retained a non-default active tag, put the inner instance on
  Untagged, rolled back a malformed DXF, and renamed and removed a drawing without disturbing
  the existing tag. Undo and Redo restored both names.
- CU02, two fresh copies of the synthetic two-Zone METr fixture. Without and with 100,000
  marked Edges, median committed edit 0.8 and 0.8 ms, Make Zone 10.3 and 9.8 ms (nine runs),
  extraction 67.8 and 73.0 ms (11 runs), local Python export 10.43 and 10.75 ms.
  Extraction documents matched byte for byte. Both translated outputs passed conformance and
  matched after the UUID and resource order normalization in `test_window_sections.py`.
  This times extraction and translation separately, excluding the panel and disk write.

## CU-03 verification

API 1.180. GPT-6.3-Astra review found stale placement and cancellation, interrupted and
overlapping picks, mutable point state, hidden field validation and precision loss.
Regression tests cover these paths. Only **Cancel import** removes a new drawing.
Closing the step leaves it available for later placement. Cancel on **Place again**
preserves the existing placement.

On macOS 26.1.188, the native picker opened the Place step on build 8ced54bfc4ca.
The original picker took the first Edge at a crowded origin. Two viewport clicks with
build 21785c28e984 returned exactly (0, 0) and (9.144, 0) m on a marked test Group.
The placement action locked the plan at 3.2 m. A separate host probe revealed inconsistent
Ruby wrappers for imported block geometry. Build 15da044e4ea6 imported five synthetic DXFs
including a repeated import and a DWG. Each DXF retained the block Edge and 28 direct
Edges. See [CAD import](../../../context/SKETCHUP_HOST_BEHAVIOR.md#cad-import).
These development checks preceded the CU03 through CU05 acceptance runs.

The 85 underlay Ruby tests (2,778 assertions), 28 dialog tests, both underlay preview
checks at 360, 420 and 1,280 px in light and dark, fixtures and `make ci` passed.

## CU-04 verification

API 1.181. GPT-6.3-Astra review led to regression tests for typed drafts replaced by picks,
stale picks and results, refused stops and grid reads, duplicate marks, stored nulls and
unnecessary refreshes. The preview now distinguishes a drawing and a height line with
the same label. Both can be named First floor.

On macOS 26.1.188, build 15086205bbed, the bridge measured 0.728 to 0.770 s to check
100,000 Edges against eight lines. An upright drawing agreed with two crossing lines and
two heights. The check skipped a line parallel to the plane. Moving the drawing by 24 mm
left the heights in agreement and gave two 24 mm offsets. Locate populated solid and
dashed segments. A selection change cleared both. Undo and Redo restored the expected
grid settings. Reopening on build ccb97178b28c preserved those settings and the offset.
See [native timings and invalidation](../../../context/SKETCHUP_HOST_BEHAVIOR.md#cad-import).
The check met the 2 s target without slicing. CU06 later covered the native panel sequence.

The 100 underlay Ruby tests (2,915 assertions), 47 dialog tests and all three underlay
browser checks passed. The previews cover 360, 420 and 1,280 px under both colour schemes.
Fixtures, manifests, ledger and `make ci` passed after wrapping a long JavaScript line.

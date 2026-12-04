# Full panel refresh cost on larger Models

DATE: 2026-12-03
STATUS: Implemented and verified on SketchUp 26.1.188.
AUTHOR: Ed May, BLDGTYP, with Codex
ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/638

## Defect

After a real Model edit, the panel's full replacement takes longer as the Model
inventory grows. The viewport can keep taking native input within the budgets
accepted for [panel interaction latency](../archive/panel-interaction-latency.md)
while the user waits longer for the updated panel.

## Evidence

The [shared interaction baseline](../native-acceptance/evidence/interaction-baseline-2026-12-03.md)
records active Ruby work, dispatch, browser render and acknowledgement on both lanes,
plus the same-Model automatic recovery save.

On SketchUp 26.1.188 for macOS, verified build `cb109bd1118d` completed matched
Push/Pull trials on both synthetic lanes. Each had 30 valid trials per condition.

| Fixture | Faces | Push/Pull script-size p95 | First acknowledged frame p95 | Added main-thread timer-gap p95 |
| --- | ---: | ---: | ---: | ---: |
| 42 Zones | 252 | 508,789 bytes | 227 ms | 19 ms |
| 167 Zones | 1,002 | 1,888,135 bytes | 677 ms | 37 ms |

The first acknowledgement includes the host, transfer and Chromium work. The timer
statistic measures the largest single interruption while the host is taking input.

## Root cause and correction

A real edit advances the Model-data generation. The background build reads
and validates the registered inventories. A complete replacement used to send
those reads even when the Model's changes left most outcomes identical.

Same-Model background refreshes now compare their authoritative outcomes with
the contiguous publication for the same file path. Equal results keep their
values, changed outcomes transfer in full, and the registered Zone and Face
lists can transfer one changed row span. Panel renderers still receive complete
current outcomes. First open, Save As, Model switches and recovery use complete
replacements. The existing host reads preserve pre-save repairs and any change
that invalidates geometry references.

The two [matched native runs](../native-acceptance/evidence/full-panel-refresh-cost-2026-12-03.md)
show where the remaining cost sits. The outgoing script and browser work fell.
Whole-Model reads remain necessary because the general native transaction and
save notifications do not identify the inventory records affected. Further
paging would change which data the view has at first paint and needs its own
acceptance cases.

## Ruled-out hypotheses

- A single main-thread stall accounts for the entire acknowledgement difference.
  The added p95 interruption differed by 19 ms across the fixtures while first
  acknowledgement differed by 450 ms.
- Gesture loss explains the delayed result. All measured Push/Pull trials reached
  the expected geometry in both fixtures.

## Verification

The [native verification](../native-acceptance/evidence/full-panel-refresh-cost-2026-12-03.md)
records matched 42- and 167-Zone Push/Pull, an actual automatic recovery save,
marked Zone edits with a held draft, exact Face references through native Undo
and Redo, first open, minimized-panel recovery, Save As, and queued pre-save
Volume protection. The formal open and closed timing matrix accepted 30 trials
per lane and condition. The smaller and dense selection screens detected zero
whole-inventory reads.

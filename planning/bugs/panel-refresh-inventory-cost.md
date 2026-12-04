# Full panel refresh cost on larger Models

DATE: 2026-12-03
STATUS: Scoped. Shared baseline captured for the remaining full-replacement cost.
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

## Root cause and proposed correction

A real edit advances the Model-data generations. The background build still reads
the complete registered Model inventories and sends a full replacement. Both the
work size and the script payload rise with the inventory. Measure active Ruby work,
serialization, transfer, Chromium receive/render and acknowledgement separately
before choosing the first cut.

A later native autosave also advanced the panel's Model-data generation without
moving the Model revision and scheduled a full replacement. Include saves on
the same path in this profiling. Keep Save As and pre-save Volume repairs in the
correctness checks.

Profile which sections actually use the changed Model data. Where section semantics
permit, send just the changed section or visible page. Keep the first-open
snapshot complete and preserve the current coherency rules for real edits,
Undo/Redo, Model switches and recovery.

## Ruled-out hypotheses

- A single main-thread stall accounts for the entire acknowledgement difference.
  The added p95 interruption differed by 19 ms across the fixtures while first
  acknowledgement differed by 450 ms.
- Gesture loss explains the delayed result. All measured Push/Pull trials reached
  the expected geometry in both fixtures.

## Verification

Repeat the exact 42- and 167-Zone native gestures. Compare per-section work, bytes
and first usable acknowledgement with the current passing package. Preserve direct
references and the held-draft behavior. Check the accepted budgets for selection,
subsequent native inputs, Undo/Redo and fresh open. Use the original synthetic
geometry, camera and conditions for comparison.

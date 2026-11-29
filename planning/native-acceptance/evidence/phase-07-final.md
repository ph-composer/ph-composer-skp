# Phase 7 final sitting, 2026-11-27 to 2026-11-28

Build: `dist/ph_composer.rbz` from `ae185885` (PR #607 head; its tree is the tree `main` holds after the squash merge), installed with `make install`. Results follow the sitting.

STATUS: Recorded. 40 cases pass and `S10` is blocked on its fixture, `results.jsonl` lines 319 to 359. Every M case of
the [Phase 7 register](../../archive/phase-07-mechanical/ACCEPTANCE.md) passes on the host: M12 is superseded and
M14b, which has no case of its own, is covered by `M13b` to `M13e` and `M14c` to `M14f`. Phase 7 is not marked complete and the packet is not archived here; a later PR does that.
ISSUE: #562

Synthetic summary. Raw Models, HBJSON, reports, captures, drivers, each case's `steps.md` and `observations.json`,
the agent transcripts and the recipe (`FINAL.md`) stay in gitignored `_private/host/phase-07-final/`.

## Build and host

- RBZ sha256 `8222cd05933e24d0b16772f878316b0314dd1106eb11c4aed4343d42617f77bd`, built once from `ae185885` and not
  rebuilt. The installed package check matches it: 878 entries, no mismatch, no extra.
- `git rev-parse ae185885^{tree}` and `e6f664df^{tree}` both read `0423d97b`. Rows 337, 338, 340, 341, 347, 349,
  351, 353, 354 and 358 (`M01`, `M02`, `M04`, `M06`, `M13a`, `M13d`, `M14a`, `M14d`, `M14e`, `M13c`) began before #607
  merged and record `ae185885`; the other 31 record `e6f664df`. `acceptance_ledger.py status` on this branch, at record time, reads
  all 41 `source_unchanged_environment_unchecked`.
- SketchUp 26.1.188, Ruby 3.2.2, macOS 26.7.1. A fresh process per case, launched by `host_bridge.py`. HBJSON reloaded
  with honeybee-core 1.64.65, honeybee-energy 1.123.23 and honeybee-ph 1.33.68; `PG03`'s PHX readback on PHX 1.59.4.

## Control route

- A panel-closed batch (2026-11-27 evening): bridge reads, native Edit-menu presses and, for `UXR-FILTER-OCC`,
  model-window captures, with no panel or viewport gesture: `M01`, `M02`, `M03`, `M04`, `M06`, `M13a`, `M13c`,
  `M13d`, `M14a`, `M14d`, `M14e`, the two 50,000 Edge measurements, then `UXR-FILTER-OCC`, `T04` and `T08`.
- Full-screen computer-use holds from the conductor for panel and viewport gestures, 2026-11-27 to 2026-11-28, in
  this order: `M05` and `M07`; the remaining M cases; nine of the Zone views repeats; then `PTAB`, `T09`, `PG03`, `S10`,
  `T05`, `HGUI` and `M15`. Ed was at the Mac for `T05`'s METr page, `HGUI`'s native panels and `M15`'s token.
- Bridge reads and labelled setup in separate calls; labelled setup is never an assertion. Native Undo, Redo, Copy and
  Paste In Place by System Events presses of the Edit menu item by its exact title.
- Exports through a labelled approved-location stand-in; the stand-ins were revoked (`T09` revoked the 21 left
  from this and earlier runs, `HGUI` 14 more from earlier runs).
- macOS Save panels and the folder picker cannot be driven by computer use (`HGUI`): Ed drove each panel and the
  results were read by the bridge.
- "Same HBJSON" on re-export (D4-52): two exports of the same Model, before save and after a fresh-process reopen. The
  raw files' `rooms` compared exactly first, then the rest after `comparable_result`'s normalisation. Each case's
  `90-same.json` or `71-same.json` reads `rooms_exact` true and `same_hbjson` true. The sharper D4-52 wording in this
  PR's ACCEPTANCE (unnormalized `rooms` first) states what these checks did, so no recorded result changes.

## Results

| Case | Line | Outcome | Assertions | Commit | Fixture sha256 | Control |
| --- | --- | --- | --- | --- | --- | --- |
| `PG03` | 319 | pass | 9 of 9 | `e6f664df` | `70e5bd6e` | combined |
| `S10` | 320 | blocked | 0 of 9 | `e6f664df` | `4873b857` | combined |
| `T05` | 321 | pass | 7 of 7 | `e6f664df` | `5ddd125b` | combined |
| `HGUI` | 322 | pass | 8 of 8 | `e6f664df` | `166a5556` | combined |
| `UXR-COLOUR` | 323 | pass | 4 of 4 | `e6f664df` | `aee432b5` | native |
| `UXR-FILTER` | 324 | pass | 5 of 5 | `e6f664df` | `bd11ee9e` | native |
| `UXR-FILTER-OCC` | 325 | pass | 5 of 5 | `e6f664df` | `ab167599` | combined |
| `UXR-HATCH` | 326 | pass | 2 of 2 | `e6f664df` | `ab167599` | native |
| `UXR-PAINT` | 327 | pass | 6 of 6 | `e6f664df` | `945a374f` | combined |
| `UXR-SOLVE` | 328 | pass | 3 of 3 | `e6f664df` | `b0a02a85` | native |
| `ZO-H1` | 329 | pass | 6 of 6 | `e6f664df` | `2ae1418d` | native |
| `ZO-H2` | 330 | pass | 7 of 7 | `e6f664df` | `eec5d356` | combined |
| `ZO-H3` | 331 | pass | 5 of 5 | `e6f664df` | `9beeed7c` | combined |
| `ZO-O7` | 332 | pass | 6 of 6 | `e6f664df` | `eec5d356` | combined |
| `PTAB` | 333 | pass | 8 of 8 | `e6f664df` | `166a5556` | combined |
| `T04` | 334 | pass | 6 of 6 | `e6f664df` | `5ddd125b` | combined |
| `T08` | 335 | pass | 9 of 9 | `e6f664df` | `ca4c148e` | bridge |
| `T09` | 336 | pass | 10 of 10 | `e6f664df` | `f84f4426` | combined |
| `M01` | 337 | pass | 2 of 2 | `ae185885` | `5114c998` | bridge |
| `M02` | 338 | pass | 3 of 3 | `ae185885` | `2ae1418d` | combined |
| `M03` | 339 | pass | 5 of 5 | `e6f664df` | `98b2c2dc` | combined |
| `M04` | 340 | pass | 5 of 5 | `ae185885` | `5114c998` | bridge |
| `M06` | 341 | pass | 9 of 9 | `ae185885` | `5114c998` | combined |
| `M07` | 342 | pass | 14 of 14 | `e6f664df` | `5a40cbc4` | combined |
| `M08` | 343 | pass | 14 of 14 | `e6f664df` | `633d1943` | combined |
| `M09` | 344 | pass | 14 of 14 | `e6f664df` | `034d4225` | combined |
| `M10` | 345 | pass | 14 of 14 | `e6f664df` | `034d4225` | combined |
| `M11` | 346 | pass | 14 of 14 | `e6f664df` | `034d4225` | combined |
| `M13a` | 347 | pass | 3 of 3 | `ae185885` | `2ae1418d` | combined |
| `M13b` | 348 | pass | 7 of 7 | `e6f664df` | `5114c998` | combined |
| `M13d` | 349 | pass | 4 of 4 | `ae185885` | `f4f7a3a7` | combined |
| `M13e` | 350 | pass | 17 of 17 | `e6f664df` | `5c70e429` | combined |
| `M14a` | 351 | pass | 3 of 3 | `ae185885` | `2ae1418d` | combined |
| `M14c` | 352 | pass | 5 of 5 | `e6f664df` | `5114c998` | combined |
| `M14d` | 353 | pass | 5 of 5 | `ae185885` | `c86794d3` | combined |
| `M14e` | 354 | pass | 5 of 5 | `ae185885` | `c86794d3` | combined |
| `M14f` | 355 | pass | 13 of 13 | `e6f664df` | `1b7a12c9` | combined |
| `M16` | 356 | pass | 7 of 7 | `e6f664df` | `4ab95a6c` | combined |
| `M05` | 357 | pass | 17 of 17 | `e6f664df` | `5114c998` | combined |
| `M13c` | 358 | pass | 6 of 6 | `ae185885` | `f4f7a3a7` | combined |
| `M15` | 359 | pass | 10 of 10 | `e6f664df` | `4bb73633` | combined |

`M05`, `M13c` and `M15` were finished last, since their repeat clauses cite the other rows.

## Per-case notes

### Panel-closed M cases

- `M01` (line 337): the export runtime completes in the installed build and both Rooms' reloaded HBJSON carry
  `ph_hvac`. The load-order clause is offline evidence since D4-65.
- `M02`, `M13a`, `M14a` (lines 338, 347, 351): each walkthrough's five registered actions; ten Edit-menu presses,
  each one step; the catalog and its ids read the same after save and a fresh-process reopen.
- `M03` (line 339): a rerun. In the first run Paste In Place pasted a stale clipboard, so `native-copy-keeps-slots`
  was unknown; the driver now waits for Edit > Copy to enable. The rerun's paste gives a third `serves.all` row with
  the copied slots. Fourteen presses each took one step, and the slots read the same after reopen.
- `M04` (line 340): base case two systems, shared case one identifier, the unserved item reported. The left-out
  export first refused `face.partner_left_out` on the reference Zones' solved wall and passed after the documented
  Attached-zone repair, as at MS1.
- `M06` (line 341): records, the foreign-variant refusal, delete in use and with a replacement in one Undo step,
  slots on export, pooling and `method_not_exported`. T4 was created at the create default of 300 L, where the
  register's finding case says 150 L; the slotting finding does not depend on capacity.
- `M13c`, `M13d` (lines 358, 349): the schedule equals the hand measurement, the moved Floor 2 line gives
  `piping.branch_unconnected` and its Locate, and identifiers hold across reopen; `M13d`'s re-export is the same
  HBJSON.
  `M13c`'s thermal-bridge repeats are `T04`, `T08` and `T09`, lines 334 to 336.
- `M14d`, `M14e` (lines 353, 354): four runs equal the ERV ducting case, `run_missing` on ERV-1, Locate through a
  wrapper and refused when hidden, the shared case's equal identifiers, the null delete's `group_unlinked`, and the
  same HBJSON on re-export. At 50,000 Edges the snapshot sections read 14.3 and 12.6 ms. The on-request
  `ducting.schedule` read 319.1 ms and `mechanical.ventilators.all` 299.9 ms; the label sets no target for them.

### Panel M cases

- `M05` (line 357): all clauses of the hold 1 unknown now pass: the By Program flow (Zone A at its Program's 18.24
  m³/h, ERV-1 shared reading 58.2 / 58.2; the dash state was not reached, since the Program gives a flow on this
  fixture) and the Serves picker inside the pane at 420 and 360 px. A units draft is committed on blur, then shown in
  the other unit. `zone-views-repeats` cites the twelve Zone views repeat rows, lines 322 to 333.
- `M07` (line 342): calculation method 2 with its badge, the Segment pooling note, identity columns hidden on all
  three tables and Locate narrowing Systems to an unserved System pass. The read-only Recirc. cells were captured
  in a supplementary process on a fresh fixture copy.
- `M08` (line 343): `blended-copy` checked by Ed's decision of 2026-11-28 in Excel. The same clipboard bytes Copy for
  the estimator wrote (sha256 checked against the saved file) were pasted at A1 of a blank workbook: label and value
  split into columns, the middle dot kept. Numbers keeps each row in one cell, recorded as a note.
- `M09` (line 344): D4-63's no-Spaces clause passes: with an Electric Heater serving Zone C (no Spaces), the Export
  tab reads "Ready to export." and lists the no-Spaces finding, whose Locate narrows Heaters to it. The code was not
  read through the bridge in that state; the sentence is the one `mechanical.zone_without_spaces` emits.
- `M10` (line 345): `save-reopen-reexport` passes on the file-level compare D4-52 set; the hold 1 swap was the readback
  helper's, not the export's.
- `M11` (line 346): every clause passes, as at hold 1, the re-export now compared by D4-52.
- `M16` (line 356): the mechanical room temperature reads 68 °F under IP, the hold 1 gap.
- `M13b`, `M14c` (lines 348, 352): made from native Line-tool lines; refusals; the Line tool in the open group; tee
  split with the copied record; one-step assign and clear; the pasted shared copy refusing until unique; the System
  and Ventilator deletes retargeting groups and Zones in one Undo step.
- `M13e` (line 350): every hold 2 and hold 3 clause in one run, the UI polish review recorded. Each bar assign was
  pressed and read; one native Undo and Redo pair was pressed, on the last assignment, and took back that assignment
  only, the next Undo title still an assign. Assign by clicking: one Undo took back the last click's piece only. `pick-reach`: native
  Select picks the line at up to 2.1 pt and misses at 3.5 pt; the pipe tool assigns at up to 4.9 pt and misses at
  6.3 pt. Hold 3 read the two as equal (hit 1.3 pt, miss 2.7 pt). Ed's decision of 2026-11-28: pass with a note, the
  alignment a follow-up.
- `M14f` (line 355): every hold 2 and hold 3 clause and the duct loop's Make in one Undo step, the UI polish review
  recorded. As in `M13e`, one Undo and Redo pair was pressed, on the last assign (ERV-2's Exhaust air at quantity 2),
  and took back that assign only. The Colour-by legends (DT-1 4.3 m, DT-2 5.5 m) equal the schedule; the Used length
  cells were not captured, and `M14d`'s `duct_types.all` read on the same case gives the same 4.3 and 5.5 m (line 353).

### Repeats

- `PG03` (line 319): the left-out Zone's offer, Make Attached zone in one Undo step, native Undo and Redo, the export
  without the left-out Zone and its Space and Edge, the PHX readback, and the move-back notice, by real clicks.
- `S10` (line 320): blocked on its fixture; see the decision below.
- `T05` (line 321): types inventory, the assign bar and the context menu by real clicks, schedule and Locate through a
  turned wrapper, the units switch, the UI polish review, and METr's third group word ("Basement floor"), read from
  Ed's signed-in METr page by screenshot only.
- `T04`, `T08` (lines 334, 335): the coincident roof Edge counts once under API 1.20 (WT-23), so the labels'
  "counted twice" case is not produced. Ed's decision of 2026-11-28 accepts count-once; both assertions pass on it.
  The 50,040 Edge measurement: `schedule.all` 1,830.6 ms, whole-panel snapshot 30,015.8 ms.
- `T09` (line 336): types authored through the panel, the bar, the menu route, the edge tool, two Models, the split,
  save and reopen, export and restoration. The 21 stand-in approved locations were revoked.
- `HGUI` (line 322): Ed drove four Save panels and the folder picker. The 2026-10 E17 copy now reads
  `face.assembly_pair_mismatch` (API 1.16); its Assembly was reassigned by labelled setup before the replace-pair
  export. The no-extension clause's first try kept the Save panel's hidden ".hbjson" and is set aside; the retry
  selected all of the name first. The library setup was restored and read equal in a fresh process. No approved
  location was added.

### Zone views repeats

- `UXR-COLOUR` (line 323): the lease contract (D4-38). Stop is the Assembly header's paint glyph, labelled "Click to
  stop painting", not a menu item as the recipe guessed.
- `UXR-FILTER`, `UXR-FILTER-OCC`, `UXR-SOLVE`, `UXR-PAINT` (lines 324, 325, 328, 327): no change from October's
  results.
- `UXR-HATCH` (line 326): the fresh process reads revision 1, modified false; October's 4 was that session's counter.
- `ZO-H1` (line 329): a long Level name is clipped at the field edge with no ellipsis when unfocused (a polish note).
- `ZO-H2`, `ZO-H3`, `PTAB` (lines 330, 331, 333): no change from October's results.
- `ZO-O7` (line 332): run 1 crashed SketchUp 26.1.188. See the decision below. The rerun passed on D4-41's text: the
  component placement was opened through Edit > Component > Edit Component, the Repair refused inside a component,
  and the exploded placement took its own Zone id.

## M15, the integrated run

Fresh process, the normal installed RBZ, MS1's reference model with M08's typed climate (fixture `4bb73633`). Ten
clauses, all pass (line 359):

1. Every family authored from scratch through the panel: ERV-1 and ERV-2, HWS-1 with H-E, H-HP, T1, T2 and T3, the
   heat pump set (ODU-A, IDU-1, HP-1, IU-1), EH-1, P-1 and F-1, each read after its create.
2. Main's mechanical settings saved; native Undo and Redo of the Save.
3. A copied Zone (independent on paste), a nested Zone (Zone A wrapped by Edit > Make Group with a labelled helper
   edge, since Make Group is greyed for one selected Group) and the copy in no Building Segment, all served.
4. Pipes and ducts drawn as loose lines with the Line tool, made with Make Piping group and Make Ducting group, and
   assigned.
5. A second Model with its own session and a Pump of its own, closed without saving.
6. Native Undo back through five PH-Composer steps and Redo of all nine entries, the families read equal after.
7. Save, quit and reopen: every family reads the same.
8. Export and reload: a register compare of every family against its row (M05's Ventilators, M07's hot water, M08's
   blend, M09 to M11's devices, M16's settings, the piping trunk and the ERV-1 duct) reads all pass; the copied
   Zone in no Segment is left out.
9. Isolated agent client sessions, at least one per family (ten in all), through the installed connection only (a This Model only
   token Ed created and connected). Each discovered, verified the Model, enumerated, read one record, edited one value
   with preview, expected revision and digest, read it back and located it. Eight sessions made an edit: ERV-1, HWS-1, IU-1, EH-1, P-1
   and F-1 notes; the Piping trunk's multiplier 1 to 2; the Ducting Outdoor air run's quantity 1 to 2. Bridge reads
   before and after each editing session show exactly that value changed. The first Piping and Ducting sessions were
   read-only: their prompt barred values that touch other records, and a group's only value is its link, so they made
   no write; a second session for each named the pipe and duct values.
   The sessions did not exercise the unassigned, unreadable, unavailable-extension, orphaned and copied objects that
   ACCEPTANCE's "Agent workflow coverage" lists; the case label asks only the per-family round trip (follow-up 71; Ed, 2026-11-28: not blocking, the label is the gate and those paths have offline coverage from the agent-workflows cases). No saved transcript holds the token. Ed revoked the token afterwards; the client entry was removed, and a
   relaunch read the token gone.
10. The stale repeats: `PG03` and `T05` pass (lines 319, 321); `S10` blocked (line 320), noted by Ed's decision.

What the agents reported the guide did not tell them, summarised under follow-up 69 below.

## Decisions recorded at the sitting

All Ed's, 2026-11-28.

- `T04` `counted-twice-undo` and `T08` `warnings-preflight-report`: count-once accepted under API 1.20 (WT-23). Both
  pass; the labels' rewording is follow-up 64.
- `M08` `blended-copy`: check in Excel. Excel splits label and value into columns, so it passes.
- `M13e` pick reach: pass with a note; aligning the pipe tool's aperture with Select's reach is follow-up 57. No code
  before the archive.
- `ZO-O7`: a native double-click on a component placement holding a Zone (one definition placed twice, both shared)
  crashed SketchUp 26.1.188 in run 1, in SketchUp's notification dispatch on the mouse-down; hold 2 crashed at the
  same step through a bridge edit-path change. Not isolated between PH-Composer's observers, another installed
  extension and SketchUp. The rerun opened the placement through Edit > Component > Edit Component and passed. Ed:
  non-blocking; file an issue (follow-up 55, filed as [#609](https://github.com/ph-composer/ph-composer-skp/issues/609)).
- `S10`: blocked on its fixture. The 2026-10 fixture keeps its Zones under the legacy Building key and Space records
  with no stored Zone id. After the Segment was adopted and the Spaces moved to their Zones by labelled setup, it
  still reads 11 `face.unclassified` (each Space Volume's floor Face and a six-Face group with no attributes) and 2
  `face.assembly_pair_mismatch`. Product or fixture is not isolated. Ed: rebuild the fixture later (follow-up 56);
  `M15`'s stale repeats pass on `PG03` and `T05` with `S10` noted; the archive proceeds.

## Follow-ups

Numbered 55 to 71 in the [P4-15 evidence](../../archive/phase-07-mechanical/evidence/p4-15-acceptance.md#follow-ups):
the ZO-O7 crash, the S10 fixture, pick reach, the UI polish mediums of M05, M07, M13e, M14f and T05, the ZO-H1 name
field, case text, two Libraries dialog notes, host tooling traps, the Make Group trap, the agent guide gaps and the
`rbz-check` stale-archive check, and the agent workflow edge objects M15 did not exercise.

## Restoration

No fault and no provider override outside the cases that state one, each restored. Every approved location the
sitting created was revoked, with 14 earlier leftovers; two approved locations older than the sitting, under a
test-project folder, remain. The library
setup was restored and read equal in a fresh process. The agent token was revoked and its client entry removed.
SketchUp was quit cleanly at the end.

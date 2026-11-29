# P4-15 evidence: acceptance and handoff, the offline part

DATE: 2026-11-25
Issue: part of [#562](https://github.com/ph-composer/ph-composer-skp/issues/562).
Base: built on `fix/phase-07-post-cap-review` at `d433b597` (PR #590), rebased onto `main` at `44ca8237` after #590 merged (its squash). Branch
`feat/phase-07-mechanical-p4-15`, worktree `.claude/worktrees/p4-15`.

Offline evidence only. No SketchUp process was started and no host case ran: Ed is not at the Mac, so step 2 of the
[stage document](../phases/p4-15-acceptance-and-handoff.md), the integrated host run, is owed to the MS3 sitting
(D4-31) as case `M15`, and every other host case to its sitting. No ACCEPTANCE row is Pass. The diff changes no
code: documentation, the ledger and one native case. Since then every owed host case, `M15` among them, ran at the
final sitting of 2026-11-27 to 2026-11-28 ("Final sitting" below).

## Step 1: offline gates

Run on the tree that became this branch's commit (documentation only on top of `d433b597`, so the code under test is
#590's head, whose tree `main` at `44ca8237` carries). Logs were saved as they ran and the figures below are read from them.

| Check | Result |
| --- | --- |
| `make coverage` (Ruby 3.2.2) | Ruby 97.4% of 38,891 lines in 618 files (minimum 93), its suite 3,618 runs, 51,083 assertions, 0 failures, 2 skips (the private climate corpus and the map data); JavaScript 97.1% of 27,248 lines in 166 files (minimum 94); Python 95.42% (minimum 92) |
| `make ui-checks` | 41 of 41 scripts pass, exit 0 (`header_checks.cjs` among them, no flake this run) |
| `make runtime-browser-check` (Chromium 88) | PASS: `chromium_88`, cross-origin isolation, single-flight boot, translation answers; cold boot 2,333 ms, warm round trip 2 ms |
| `vendor.py --check` | Runtime verified: 238 assets, 8 wheels, 23,229,238 bytes (the runtime payload) |
| `vendor.py --pins-check` | Wheel pins agree: 8 wheels |
| `tools/rbz/build.py --check` (the packaged inventory) | RBZ verified: 877 files, 9,097,026 bytes, 27,943,244 bytes installed |
| PHX round trips | 29 executed, 0 skipped (below) |
| `make ci` on Ruby 3.2.2 and on 2.7.2 | Pass on each, on `e372fa8f` (this commit rebased onto `main`) with the ledger lines recording #590's merge uncommitted: 3,618 runs, 51,083 assertions, 0 failures, 2 skips; JavaScript 1,253 pass; Python 514 passed, 1 skipped; hostkit 48 runs; RBZ 27,943,244 bytes installed. A first attempt on `4d2a6699` was stopped in its syntax step: a SketchUp process the stage had not started was running; the coordinator quit it before these runs |


### The installed size

| Figure | Bytes |
| --- | --- |
| Ceiling (`installed_ceiling_bytes`) | 28,000,000 |
| Baseline Phase 6 reset at its entry (`installed_baseline_bytes`, F37) | 26,093,959 |
| Growth allowance (`installed_growth_bytes`) | 2,500,000, so the growth limit is 28,593,959 |
| Installed at P4-01's entry, on `main` | 26,841,808 |
| Installed on this head | 27,943,244 |
| Growth over the baseline | 1,849,285, inside the 2,500,000 allowance |
| Under the ceiling | 56,756 |

The ceiling is the nearer limit, as the stage document says. **Proposed new baseline: 27,943,244 bytes**, the
installed size at this phase's close. The reset "by a recorded decision" is Ed's and is not made here: the gate
keys in `tools/runtime/vendor.py` are unchanged. With the growth allowance kept at 2,500,000 the ceiling stays the
binding limit, leaving 56,756 bytes for the next phase, so the reset also needs Ed's call on the ceiling or the
allowance.

**Closeout, 2026-11-27 ([D4-50](../DECISIONS.md#part-7-closeout-decisions-2026-11-27)).** The table above is the
2026-11-25 measurement against the old keys. #592 to #606 added 44,687 bytes to it. Ed reset the baseline to
27,987,931 bytes, the size put to him for `main` at `6cad268e`, raised the ceiling to 30,000,000 and kept the growth
allowance at 2,500,000. On the closeout branch `make rbz rbz-check` reads "RBZ verified: 878 files, 9110858 bytes,
27987937 bytes installed" with only the keys changed (6 bytes over the figure put to Ed; P4-10 saw the same 6 bytes
between its Ruby 3.2.2 and 2.7.2 builds). On the PR's last code commit, `01c212b5`, `make ci` reads "RBZ verified:
878 files, 9111308 bytes, 27989751 bytes installed" with D4-63's finding, its guide lines and the API notes: 1,820
over the new baseline and 2,010,249 under the new ceiling.

## Step 3: the register

Each row's offline evidence is its stage's evidence file; nothing is Pass. "Sitting" is the batch D4-31 sets.

| Row | Stage | Offline evidence | Sitting | Host case | Repeated with it |
| --- | --- | --- | --- | --- | --- |
| M01 | P4-01 | [p4-01-contracts](p4-01-contracts.md) | MS1 | `M01` | |
| M02 | P4-02 | [p4-02-ventilator-kind](p4-02-ventilator-kind.md); the delete-in-use clause in [p4-03-serves](p4-03-serves.md) | MS1 | `M02` | |
| M03 | P4-03 | [p4-03-serves](p4-03-serves.md) | MS1 | `M03` | |
| M04 | P4-04 | [p4-04-ventilator-export](p4-04-ventilator-export.md) | MS1 | `M04` | |
| M05 | P4-05, post-cap fixes | [p4-05-systems-tab](p4-05-systems-tab.md), [post-cap-review](post-cap-review.md) | MS2 | `M05` | `ZO-H1`, `ZO-H2`, `ZO-H3`, `ZO-O7`, `PTAB`, `HGUI`, `UXR-SOLVE`, `UXR-FILTER`, `UXR-HATCH`, `UXR-PAINT`, `UXR-COLOUR`, `UXR-FILTER-OCC` (P4-05's evidence, "the Zone views cases") |
| M06 | P4-06 | [p4-06-hot-water-records](p4-06-hot-water-records.md) | MS2 | `M06` | |
| M07 | P4-07 | [p4-07-hot-water-view](p4-07-hot-water-view.md) | MS2 | `M07` | |
| M08 | P4-08 | [p4-08-heat-pumps](p4-08-heat-pumps.md) | MS3 | `M08` | |
| M09 | P4-09 | [p4-09-electric-heaters](p4-09-electric-heaters.md) | MS3 | `M09` | |
| M10 | P4-10 | [p4-10-pumps](p4-10-pumps.md) | MS3 | `M10` | |
| M11 | P4-11 | [p4-11-fans](p4-11-fans.md) | MS3 | `M11` | |
| M12 | P4-12 | Superseded by Phase 6's Equipment Sets (PG07, PG10, PG11b) | none | none | |
| M13a | P4-13a | [p4-13a-pipe-types](p4-13a-pipe-types.md) | MS3 | `M13a` | |
| M13b | P4-13b, P4-14c2 | [p4-13b-piping-groups-and-assignment](p4-13b-piping-groups-and-assignment.md), [p4-14c2-line-group-operations](p4-14c2-line-group-operations.md) | MS3 | `M13b` | |
| M13c | P4-13c | [p4-13c-tree-and-schedule](p4-13c-tree-and-schedule.md) | MS3 | `M13c` | `T04`, `T08`, `T09` (P4-13c's evidence, "The move") |
| M13d | P4-13d | [p4-13d-piping-export](p4-13d-piping-export.md) | MS3 | `M13d` | |
| M13e | P4-13e, post-cap fixes | [p4-13e-piping-view](p4-13e-piping-view.md), [post-cap-review](post-cap-review.md) | MS3 | `M13e` | |
| M14a | P4-14a | [p4-14a-duct-types](p4-14a-duct-types.md) | MS3 | `M14a` | |
| M14b | P4-14b | [p4-14b-line-group-layer](p4-14b-line-group-layer.md) | MS3 | none of its own: `M13b` to `M13e` run on the moved code | |
| M14c | P4-14c, P4-14c2 | [p4-14c-ducting-groups-and-assignment](p4-14c-ducting-groups-and-assignment.md), [p4-14c2-line-group-operations](p4-14c2-line-group-operations.md) | MS3 | `M14c` | |
| M14d | P4-14d | [p4-14d-duct-runs-and-schedule](p4-14d-duct-runs-and-schedule.md) | MS3 | `M14d` | |
| M14e | P4-14e | [p4-14e-ducting-export](p4-14e-ducting-export.md) | MS3 | `M14e` | |
| M14f | P4-14f, post-cap fixes | [p4-14f-ducting-view](p4-14f-ducting-view.md), [post-cap-review](post-cap-review.md) | MS3 | `M14f` | |
| M15 | P4-15 | This file | MS3 | `M15` (added to `cases.json` by this stage) | the integrated run; the stale cases below that Ed assigns to it |
| M16 | P4-08b, post-cap fixes | [p4-08b-segment-mechanical-settings](p4-08b-segment-mechanical-settings.md), [post-cap-review](post-cap-review.md) | MS3 | `M16` | |

One clause needs a word at the sitting. The cases `M04`, `M06`, `M08` to `M11`, `M13d`, `M14e` and `M16` ask that save,
reopen and re-export give the same HBJSON (`M14e` already narrows it to the same ventilation systems). P4-13d's review noted that two Python processes give canonical HBJSON differing in
`team` identifiers, `bldg_segments` and list order, so a whole-file byte comparison cannot hold; P4-13d compared the
hot water systems and piping, which were identical. The MS1 sitting reproduced the difference
([phase-07-ms1](../../../native-acceptance/evidence/phase-07-ms1.md)), and Ed ruled on 2026-11-27 that those clauses
compare by section (D4-52): `rooms` exact, honeybee-ph's random identifiers masked, the `properties.energy` lists as
sets.

**Re-export pairs, read at closeout on 2026-11-27.** Each of the nine cases saved its first export and its re-export
after save and a fresh-process reopen in the private run directories of MS1 to MS3. Read as files, every pair
(`M04`, `M06`, `M08`, `M09`, `M10`, `M11`, `M13d`, `M14e`, `M16`) has equal byte length and `rooms` exactly equal,
and the two files are equal in full once normalised as [ACCEPTANCE](../ACCEPTANCE.md) states above its register
(the normalisation of `comparable_result` in `tools/runtime/browser_check.py`): the 30 UUIDs under
`properties.ph.team` and `properties.ph.bldg_segments` (55 in `M08` and `M16`, which have two Segments) masked
wherever they repeat, and the seven unordered `properties.energy` collections compared as sets of whole records,
with the order inside each record kept. This is a read of saved files, not a ledger result: the sittings recorded
narrower comparisons (the sections each case names), every one of those rows is stale, and D4-52's comparison is
what the reruns at the final sitting record.

## Owed host cases, by sitting

From `acceptance_ledger.py status` on this head, with `--changed` for each of the 449 paths
`git diff --name-only 73936d2a^ 44ca8237` names (every Phase 7 change up to #590): 165 cases with `M15`, of which 113 `needs_recheck`, 36
`not_run`, 10 `historical_affected`, 5 `source_unchanged_environment_unchecked` and 1 `deferred`.

| Sitting | Cases | Count |
| --- | --- | --- |
| MS1 | `M01`, `M02`, `M03`, `M04` | 4 |
| MS2 | `M05`, `M06`, `M07`; with `M05`, the twelve Zone views cases in the register's M05 row | 3 + 12 |
| MS3 | `M08`, `M09`, `M10`, `M11`, `M13a`, `M13b`, `M13c`, `M13d`, `M13e`, `M14a`, `M14c`, `M14d`, `M14e`, `M14f`, `M16` and `M15` last; with `M13c`, `T04`, `T08`, `T09` | 16 + 3 |
| Not assigned: stale, and `--changed` names a Phase 7 path in its dependencies | `A02`, `A04`, `A05`, `A09`, `A11`, `R01` to `R06`, `E14`, `E15`, `E17`, `GH41`, `GH43`, `GH47`, `S02`, `S10`, `SH3-A8P`, `SH3-A8E`, `T03`, `T05`, `LH1`, `AW01`, `AW02`, `AW05`, `AW05R`, `AW10`, `EUD09`, `EUD09X`, `CM01`, `CM02`, `CM05` to `CM12`, `SD06`, `SD07`, `PG01`, `PG03`, `PG05`, `PG06`, `PG12` | 48 |
| Not assigned: stale, and no Phase 7 path is in its dependencies (stale from earlier changes) | `UXK1`, `R11H`, `E18`, `S01`, `S03` to `S09`, `S11`, `PS1` to `PS9`, `DV1` to `DV5`, `T01`, `T02`, `T06`, `T07`, `AW03`, `AW04`, `AW06` to `AW08`, `AW09`, `AW09M`, `AW10G`, `AW10H`, `CM04`, `SD01` to `SD05`, `PG02`, `PG08`, `PG09`, `PG11`, `PG11b` | 50 |
| Outside the sittings | `E01` to `E13` never run in this ledger; `CM03`, `PG04`, `PG07`, `PG07b`, `PG10` source unchanged with the environment unchecked; `A01`, `A03`, `A06` to `A08`, `A10`, `A12` to `A14`, `A16` historical; `A15` deferred to metr-export | 29 |

Most of the 48 are named only because `extension.rb`, `shell/api.rb`, `index.html` or a shared kit file changed with
every stage. Which of them the MS3 sitting repeats is Ed's call ("For Ed"); no stage document names them.

### After the sittings and the first hold (2026-11-26)

The table above is the 2026-11-25 snapshot. The MS1 to MS3 sittings and the conductor's first full-screen hold
recorded the assigned cases as below ([phase-07-ms1](../../../native-acceptance/evidence/phase-07-ms1.md),
[phase-07-ms2](../../../native-acceptance/evidence/phase-07-ms2.md),
[phase-07-ms3](../../../native-acceptance/evidence/phase-07-ms3.md)).

| Sitting | Pass | Recorded unknown or fail | Still owed |
| --- | --- | --- | --- |
| MS1 | `M02`, `M03`, `M04` | `M01` unknown (load order not observable on the host) | none run again |
| MS2 | `M06`, `UXR-FILTER-OCC` | `M05`, `M07` unknown (hold 1) | the eleven other Zone views repeats (`ZO-H1`, `ZO-H2`, `ZO-H3`, `ZO-O7`, `PTAB`, `HGUI`, `UXR-SOLVE`, `UXR-FILTER`, `UXR-HATCH`, `UXR-PAINT`, `UXR-COLOUR`), to hold 2 |
| MS3 | `M09`, `M11`, `M13a`, `M13d`, `M14a`, `M14d`, `M14e`, `T04`, `T08`, `T09` | `M08`, `M10`, `M16` unknown (hold 1); `M13c` unknown; `M13b`, `M14c` fail (`groups.create` crashes SketchUp) | after the crash fix, to hold 2: `M13b`, `M13c`, `M13d`, `M13e`, `M14c`, `M14d`, `M14e`, `M14f`, `M15` |

`M13d`, `M14d` and `M14e` are Pass today; the fix to the create step stales them. The unknown clauses of `M05`,
`M07`, `M08` and `M16` need a rerun, not yet assigned to a sitting; `M10`'s waits on decision 3 below (its
re-export differs in list order only). The 48 stale cases not assigned to a sitting are unchanged.

### Closeout screening, 2026-11-27 (D4-51)

Recomputed on `main` at `6cad268e` with `acceptance_ledger.py status` and each case's `paths` against
`git diff 73936d2a^ 6cad268e`: 70 stale cases outside M01 to M16 name a path Phase 7 changed, the 48 above and 22
more since #592 (`AW03`, `AW09`, `AW09M`, `AW10G`, `AW10H`, `PG02`, `PG04`, `PG07`, `PG07b`, `PG08`, `PG11`, `PG11b`,
`R11H`, `S01`, `S05`, `S08`, `S09`, `SD03`, `SD05`, `T06`, `T07`, `UXK1`), mostly through #604's quoted Zone names,
`colour_by/palette.rb` and the busy message. Phase 7 modified 43 shipped files that predate it. Read by diff, two of
those changes alter what an older case observes, and the final sitting repeats the cases whose text is the changed
behaviour:

| Behaviour changed | Repeated at the final sitting |
| --- | --- |
| Spaces' export projection leaves out the Spaces of a Zone in no Building Segment and gives every Zone holding a Space a row with its `space_count` (`features/spaces/export.rb`), which Programs reads for net volume and iCFA | `PG03` (the left-out Zone, its Spaces and Edges absent from the HBJSON) and `S10` (the Spaces export and reload) |
| The shared Delete dialog and inventory table (`html/inventory_forms.js`, `html/inventory.js`): usage combined from several contributors, Clear offered per record, a blocked state | `T05` (delete with a replacement on a Types tab); `HGUI`, `PTAB` and the `UXR` cases are in the sitting already |

Not repeated, and left `needs_recheck` with their last outcome, since the ledger has no waived state:

- the cases over code rewritten with the same result intended: default names through `Records::Names.numbered`, the
  delete-in-use scan, name comparison by Unicode fold (#592) and the thermal-bridge chain rule moved to
  `core/edge_runs.rb`;
- the export-only cases, because the nine new Python sections run in every M export case and in `M15`;
- Climate's cases, changed by addition only;
- the agent cases, because `M15` records an agent client session per new family;
- the cases that name only files every stage touched (`extension.rb`, `shell/api.rb`, `index.html`, shared kit files).

Phase 7 closes on M01 to M16 ([ACCEPTANCE](../ACCEPTANCE.md), "Completion boundary"). `M15`'s last clause names
`PG03`, `S10` and `T05`.

### Final sitting, 2026-11-27 to 2026-11-28

Every case owed above has one recorded outcome from one sitting on an RBZ built from `main`'s tree (reruns, such as `M03`'s and `ZO-O7`'s, are in the summary) ([phase-07-final](../../../native-acceptance/evidence/phase-07-final.md),
`results.jsonl` lines 319 to 359): every M case, `M15` last, the twelve Zone views repeats, `T04`, `T08`, `T09`,
`PG03` and `T05` pass; `S10` is blocked on its fixture (follow-up 56). The other stale cases stay `needs_recheck`, as
D4-51 chose.

## Steps 4 and 5: context and product documents

| Document | State | Change here |
| --- | --- | --- |
| `context/UBIQUITOUS_LANGUAGE.md` | Mostly current from each stage | The Systems table's heading drops "for planned features"; Equipment names the `ph_composer.mechanical` feature; a Ventilator row, a Piping and a Ducting row added; "Ventilation assignment" corrected: Serves on the Zone, no per-Space assignment (F25) |
| `docs/USER_DATA.md` | A row per new entity since each stage | "Objects without a map of their own" adds the Building Segment's mechanical settings, the blended heat pump and pipe and duct runs |
| `context/CONTRACTS.md` | Current: "Mechanical equipment", "Hot water piping", "ERV ducting" and the piping section that adds to another section's objects | None |
| `context/TECH_STACK.md` | Current: "Edge-owned assignments" covers piping, ducting and `line_groups/`; Mechanical adds no host behaviour beyond Zones' staged extension | None |
| `context/EXTENSIBILITY.md` | "Line groups" covers `line_groups/` and `html/line_groups/` | A paragraph on the three Phase 7 features: Serves as the second feature payload on the Zone record after Programs' assignment, piping and ducting above Mechanical, and their sections adding to a required section's objects before attach |
| `context/AGENT_INTERFACE.md` | Current to API 1.108, one paragraph per stage | None |
| `docs/PRODUCT.md` | Ventilators, hot water, pumps, fans, electric heaters, piping and ducting current | "Add heat pumps" added (it had none); "Export HBJSON" says what the HBJSON carries for equipment |
| `docs/API_REFERENCE.md`, its "API changes" rows, `docs/AGENT_GUIDE.md` | Generated and current: `make fixtures` and `fixtures-check` pass, and the guide has a recipe per family, piping and ducting | None, so the shipped guide and the installed size do not move |

`docs/` has no em or en dash (`grep` for both, 0 hits). `docs-pass` ran before the gate.

## Step 6: handoff

### PHX round trips (D4-25)

`uv run --group phx pytest tests/python` on this head: 514 passed, 1 skipped (`test_map_borders.py`, which needs `PH_COMPOSER_MAP_DATA`). The round trips alone: 29 executed, 0 skipped,
of which these 19 are this phase's:

| File | Tests | Stage |
| --- | --- | --- |
| `test_shared_ventilator_phx_round_trip.py` | 1 | P4-01 |
| `test_ventilation_phx_round_trip.py` | 2 | P4-04 |
| `test_hot_water_phx_round_trip.py` | 2 | P4-06 |
| `test_heat_pumps_phx_round_trip.py` | 1 | P4-08 |
| `test_mechanical_segment_phx_round_trip.py` | 1 | P4-08b |
| `test_electric_heaters_phx_round_trip.py` | 1 | P4-09 |
| `test_pumps_phx_round_trip.py` | 3 | P4-10 |
| `test_fans_phx_round_trip.py` | 3 | P4-11 |
| `test_piping_phx_round_trip.py` | 2 | P4-13d |
| `test_ducting_phx_round_trip.py` | 3 | P4-14e |

The other ten predate the phase (site, shading, Building Segment, certification, airtightness, airflow, Programs).

### METr rows

Every METr file and import row this packet names is in [metr-export's STATUS](../../../features/unscheduled/metr-export/STATUS.md),
"From Phase 7, mechanical", ten rows, owner that packet when Ed schedules it: duct `lassVU`, the pipe diameter enum,
the recirculation heat loss coefficient, distribution pipe temperature and hours, the shared item, the duct quantity
with no carrier, the fan exhaust quantity PHX 1.59.4 drops, the re-export that is not byte-identical, cooling over
200 kW, and the piping calculation method.

### honeybee_ph#135

`gh issue view 135 -R PH-Tools/honeybee_ph` on 2026-11-25: open, no comments, last updated 2026-10-22. The simplified
hot water methods stay out of the export; `mechanical.method_not_exported` still notes a System that sets one.

### Units Q2 and Q3

Closed in the [units packet](../../../features/cross-phase/units/STATUS.md). Q2: a Pipe Type's diameter is one of METr's eight
nominal sizes, stored in mm and shown by its inch size (P4-13a). Q3: `electric_efficiency`, `volume_l`,
`annual_minutes` and `hours_per_day` in both registries, `percent` and `capacity` in the panel's; `capacity` has no
Ruby report row because no report shows one.

## Step 7: tracking

The packet [STATUS](../STATUS.md), its README, the three feature packets' STATUS files, `planning/STATUS.md` and the
roadmap's Phase 7 table and ledger say P4-15 is in review with every host case owed. Phase 7 is not complete, the
packet is not archived, M15 is not Pass and no `Closes #562` PR is opened. The roadmap records that Phase 7 closing is
the MVP boundary D1 set, not yet reached. That was the state on 2026-11-25; the final sitting passed `M15` and every
M case, and the phase closed and was archived on 2026-11-28 ([STATUS](../STATUS.md#closure-2026-11-28)).

## For Ed

One line each, with its source (paths under this packet unless they say otherwise). Decisions first, then follow-ups.
Rows marked "not re-verified" were collected from the evidence files and not checked against the code here.

### Decisions

All fifteen were answered by Ed on 2026-11-27, each as recommended, after a second read against `main` at
`6cad268e`; the answers are [DECISIONS, Part 7](../DECISIONS.md#part-7-closeout-decisions-2026-11-27), D4-50 to
D4-64 in this order. Rows 1 to 3 were stale by then and are corrected below; row 6 was verified.

| # | Item | Source | Answer, 2026-11-27 |
| --- | --- | --- | --- |
| 1 | Reset the installed-size baseline and say whether the 2,500,000 growth allowance or the 28,000,000 ceiling moves. Corrected 2026-11-27: #592 to #606 took the size on `main` to 27,987,931 bytes at `6cad268e`, about 12 KB under the ceiling, not the 27,943,244 and 56,756 proposed above | This file, step 1; stage document step 1 | D4-50: baseline 27,987,931, ceiling 30,000,000, allowance unchanged |
| 2 | Which of the stale cases Phase 7's changes name the final sitting repeats (no stage document names them). Corrected 2026-11-27: 70 on `6cad268e`, the 48 above and 22 more | This file, "Owed host cases" and "Closeout screening" | D4-51: `PG03`, `S10` and `T05`; the rest stay `needs_recheck` |
| 3 | "Same HBJSON" on re-export (cases `M04`, `M06`, `M08` to `M11`, `M13d`, `M14e`, `M16`): compare the sections, as P4-13d did, or the whole file, which differs across Python processes. Corrected 2026-11-27: the difference is reproduced (MS1's evidence, and the nine saved pairs, "Re-export pairs" above): random identifiers on honeybee-ph objects the export never names, and list order under `properties.energy`; `rooms` is identical | p4-13d-piping-export, "Review"; ACCEPTANCE M04, M14e, M16 | D4-52: by section, `rooms` exact, random identifiers masked, energy lists as sets |
| 4 | A duct run of quantity N exports as N identical elements, so METr lists N rows of quantity 1; built as inferred. The alternative is carrying it in `user_data` | p4-14e-ducting-export, "Recorded at implementation"; phases/p4-14-erv-ducting, "Inferred in planning" | D4-53: keep |
| 5 | Whether a Ventilator's own Quantity should multiply its ducts (a Ventilator of Quantity 40 exports the ducts drawn for it) | phases/p4-14-erv-ducting, "Inferred in planning" | D4-54: keep; the ducts are one unit's |
| 6 | A large duct quantity multiplies the HBJSON, each element once per served Room; only the 10,000 cap bounds it | p4-14e-ducting-export, "Review" (verified 2026-11-27) | D4-55: keep the cap |
| 7 | `ducting.group_unlinked`'s Locate opens the group and selects that run's ducts, not the Group (a conductor decision; selecting the Group needs a new view command) | p4-14d-duct-runs-and-schedule, "Inferred beyond the stage doc"; p4-14e-ducting-export | D4-56: keep |
| 8 | P4-13 inference: a pipe tree lives in one Piping group, so a riser group with per-floor branch groups does not export | phases/p4-13-hot-water-piping, "Inferred in planning" | D4-57: keep; cross-group risers are follow-up 43 |
| 9 | P4-13 inference: recirculation temperature and hours, and a trunk's multiplier and demand recirculation, sit on the pipe assignment, not on the group or System | phases/p4-13-hot-water-piping, "Inferred in planning" | D4-58: keep |
| 10 | P4-13 inference, built in P4-13e: the Systems table's recirculation field moved from Mechanical to piping, removing a shipped API field | phases/p4-13-hot-water-piping; phases/p4-13e-piping-view, "Inferred in planning" | D4-59: keep |
| 11 | The Hot Water System delete routes foreign referrers through the generic `request.retarget_references` (a conductor decision at P4-13b, reused by the Ventilator delete) | p4-13b-piping-groups-and-assignment, "Inferred beyond the stage doc" | D4-60: keep |
| 12 | Three estimator expressions kept faithfully in the heat pump blend: HSPF weighted by cooling share; the HSPF derating's temperature term; v25.1.2's SEER branch picked by the entered SEER | p4-08-heat-pumps, "Departures and choices" | D4-61: keep, faithful to v25.1.2 |
| 13 | Summer ventilation's omitted values export honeybee-ph's class defaults (extract fan power 0.0 Wh/m³, night minimum 0.0 °C), not the Grasshopper component's (0.65 Wh/m³, 22 °C) | p4-08b-segment-mechanical-settings, "For Ed's judgment" | D4-62: keep the class defaults; revisit when PHX writes them |
| 14 | An Electric Heater on a Zone with no Spaces reaches the HBJSON but not PHX; Pumps and Fans have a finding for this, heaters none | p4-09-electric-heaters, "For Ed's judgment" | D4-63: change, built in the closeout PR; follow-up 44 for the other families |
| 15 | A Fan's linked supportive device takes its quantity, but PHX 1.59.4 drops the exhaust ventilator's, so WUFI-Passive and METr see one exhaust device per Fan | p4-11-fans, "Departures and choices"; metr-export STATUS | D4-64: keep; PH-Tools/PHX#177 filed |

### Follow-ups

| # | Item | Source |
| --- | --- | --- |
| 16 | `17b07275`, #590's last commit, merged past its cap. A read-only `codex -m gpt-6.2-sol review --commit` on 2026-11-25 found one live P3: the citation lint flags valid compact SVG path data such as `M12.5.6v16` (no shipped file has it today). P4-01's `dd8a3ad7` and P4-02's `603bf5e5` were among the eighteen #589 read (its table cites both); a second read of each found nothing live beyond row 21. The P3 is fixed by #592 (2026-11-25) | post-cap-review, "Live findings"; this stage's review |
| 17 | The agent `discover` index is past its 20 KiB budget (`Discovery::INDEX_BYTES`), so it answers counts, not names; raise the budget or trim the index | p4-05-systems-tab, "Departures and choices"; the stage brief |
| 18 | Upstream, PH-Tools/PHX: the exhaust ventilator's quantity is dropped (row 15). Filed 2026-11-27 as [PH-Tools/PHX#177](https://github.com/PH-Tools/PHX/issues/177); when it is fixed, bump the pin and assert the quantity in the Fan round trip (D4-64) | p4-11-fans |
| 19 | Upstream, honeybee-ph: recirculation runs of 3.3 m and 1.7 m at 24 h read 23 h (`int()` truncation); Ruby matches the export on purpose | p4-13c-tree-and-schedule; p4-13d-piping-export |
| 20 | Upstream, honeybee_ph#135 (open): the calculation-method field; `piping_calc_method` is a guessed attribute until it lands | p4-06-hot-water-records; STATUS, "Deferred" |
| 21 | `Records::Names.unique!` compares case in ASCII only (`casecmp`) while `copy_name` uses `downcase`, so with `ÉRV` and `érv (copy)` a Duplicate skips to `ÉRV (copy 2)` though `ÉRV (copy)` is accepted; left to #321, which has since merged without changing it (checked on `main` 2026-11-25). Fixed by #592 (2026-11-25): both compare with `downcase(:fold)` | p4-13a-pipe-types; post-cap-review |
| 22 | Core `Descriptor#patch_schema` admits null for required fields on update, for every kind | p4-13a-pipe-types, Codex cycle 1 (not re-verified) |
| 23 | Share one `zones.all` read across snapshot sections (Mechanical reads Zones four times per `ventilators.all`) | p4-03-serves; p4-05-systems-tab (not re-verified) |
| 24 | `OccurrencePath.resolve` scans each level per row; index it if a large Model is slow on the host | p4-01-contracts; p4-05-systems-tab (not re-verified) |
| 25 | Lift `Mechanical::CatalogOperations` to `core/`: piping and ducting call it across features | p4-13a-pipe-types, "Inferred beyond the stage doc" |
| 26 | The engine has no batch removal check, so a clear of many ids runs one `reference.in_use` check per id | p4-13b; p4-14c (not re-verified) |
| 27 | Metadata reads and a guarded metadata update for Piping and Ducting groups and their Edges (`docs/USER_DATA.md` says "Not yet") | p4-13b, Codex cycle 1 |
| 28 | The shared selection read's single `write_refusal` and its order in `LineGroups::Selection` | p4-14c2-line-group-operations; p4-14c |
| 29 | The piping and thermal-bridge schedule Locate keeps the older carry-forward revision flag | p4-13e-piping-view, Codex cycle 1 (not re-verified) |
| 30 | Ducting's type, group and shared findings are short twins of piping's; a consolidation candidate | p4-14d-duct-runs-and-schedule, "Recorded at implementation" |
| 31 | Line-group layer follow-ups, each changing piping too: id patterns on stored references, compact or capped detail rows, used length measured after the page check, `shared` from real placement counts, `duct_types.list` walking before paging | p4-14d, "Review" (not re-verified) |
| 32 | A Duct or Pipe Type whose only Edges sit outside every group reads as unused, then the host refuses the delete | p4-14f-ducting-view, Codex cycle 2 (not re-verified) |
| 33 | Locate on a run of more than 10,000 lines sends more paths than `runs.locate` takes (both features) | p4-14f, Codex cycle 2 (not re-verified) |
| 34 | The preview host's Assign leaves its synthetic runs unchanged; a Ventilator named "No Ventilator" groups with unlinked runs | p4-14f, Codex cycle 2 (not re-verified) |
| 35 | No duct tool (about 20 KB in the pipe tool's shape); Select then Assign is the route. The edge tool's shared seam stays undecided | phases/p4-14-erv-ducting; p4-13e-piping-view |
| 36 | Focus after a Serves save, shared by every Serves table | p4-09-electric-heaters, Codex cycle 1 |
| 37 | `incomplete` usage in the Ventilator, Pump, Fan and Electric Heater delete dialogs, as the heat pumps have | post-cap-review, "Follow-ups, not in this PR" |
| 38 | Exact clipboard digits for lengths in a dimension format | post-cap-review, "Follow-ups, not in this PR" |
| 39 | A refused duct Assign keeps its quantity draft | post-cap-review, "Follow-ups, not in this PR" |
| 40 | Carry canonical values through the clipboard past the parser's nanounit | post-cap-review, "Declined in cycle 2" |
| 41 | The recirculation heat loss coefficient is not shown, and distribution pipes export at 60 °C and 24 h; what METr does with them is metr-export's | phases/p4-13-hot-water-piping; metr-export STATUS |
| 42 | Installed size: keep one copy of the licence text that `vendor/licenses/` and `LICENSE.txt` repeat, about 173 KB, with `THIRD_PARTY_NOTICES.md` reworded; needs a licensing judgment | DECISIONS D4-50 (not re-verified) |
| 43 | Cross-group pipe risers: a riser drawn in one Piping group taking branches drawn in other groups, one per floor. Today a branch in another group raises the blocking `piping.branch_unconnected` | DECISIONS D4-57 |
| 44 | The no-Spaces finding (`mechanical.zone_without_spaces`) for heat pumps, tanks and hot water heaters, which PHX also reads through a Room's Spaces; D4-63 gave it to Electric Heaters only | DECISIONS D4-63 |
| 45 | A deterministic export: fixed identifiers on the honeybee-ph objects the export never names and sorted `properties.energy` lists, so a re-export is byte-identical. Every canonical hash moves and every export host case goes stale | DECISIONS D4-52; metr-export STATUS |
| 46 | A valid Ducting group that is locked, shared or nested blocks a Ventilator delete but `ducting.ventilators` lists it among the linked groups, not the blocking ones | Recorded at closeout, 2026-11-27 (not re-verified) |
| 47 | The repair guidance for a System or Ventilator delete stranded by an invalid Piping or Ducting group comes only from the retargeter, when it records `validation.failed` for a group it matched: a delete with a replacement or null, over a group whose link holds the id. A delete with neither, a group that names the record only in a malformed link or an extension envelope, and an invalid group that is also locked do not get it. The API 1.111 note is scoped to that in the closeout PR; the refusals themselves are unchanged | Codex review of `5f29e2c1` and `ae92b7ac`, 2026-11-27 |
| 48 | Thermal Bridge Types and Assemblies have no colour reset: their reads name no default colour, so the shared picker shows none (D4-49) | Recorded at closeout, 2026-11-27 (not re-verified) |
| 49 | The busy notice maps only the Line tool to its menu name; Push/Pull, Move and Rotate fall back to "A SketchUp tool", and Rotate's host name carries a bracket ("Rotate (RotateTool)") (D4-45) | Recorded at closeout, 2026-11-27 (not re-verified) |
| 50 | A Pipe Type or Duct Type stored before #604 has no assigned colour (D4-43) | Recorded at closeout, 2026-11-27 (not re-verified) |
| 51 | Codex's declined refactor of the one Model walk in `ducting.ventilators` to a named result | Recorded at closeout, 2026-11-27 (not re-verified) |
| 52 | No JavaScript test covers the plural Make notice, "Removed 2 Faces" (D4-39) | Recorded at closeout, 2026-11-27 (not re-verified) |
| 53 | Nothing asserts which of `honeybee_ph` and `honeybee_phhvac` is imported first in the export runtime (D4-65): the `hvac_seam` probe runs after a translation, and honeybee's core imports every installed extension when it first loads. A probe that records first imports in a fresh Pyodide runtime would settle it, if the order is ever shown to matter | Codex review of #607, 2026-11-27 |
| 54 | The user guide and the agent guide say a Pump or a Fan warns on "a Zone with no Spaces"; the finding is for an exported Zone, and a Zone in no Building Segment gets `mechanical.zone_left_out`. The Electric Heater lines say "exported" since the closeout PR | Codex review of #607, cycle 2, 2026-11-27 |
| 55 | A native double-click on a component placement holding a Zone (one definition placed twice, both shared) crashed SketchUp 26.1.188 in `ZO-O7`'s first run, in SketchUp's notification dispatch on the mouse-down; hold 2 crashed at the same step through a bridge edit-path change. Not isolated between PH-Composer's observers, another installed extension and SketchUp, so not called a PH-Composer defect. Opening the placement through Edit > Component > Edit Component did not crash. Ed, 2026-11-28: non-blocking, file an issue: [#609](https://github.com/ph-composer/ph-composer-skp/issues/609) | [phase-07-final](../../../native-acceptance/evidence/phase-07-final.md), `ZO-O7` |
| 56 | Rebuild the `S10` fixture on the current Zone and Space schema, then rerun `S10`. The 2026-10 fixture keeps its Zones under the legacy Building key and Spaces with no stored Zone id; after adoption and labelled moves it still reads 11 `face.unclassified` (Space Volume floor Faces and a six-Face group with no attributes) and 2 `face.assembly_pair_mismatch`. Whether the Zone face scan should skip Space Volume geometry is not isolated. Ed, 2026-11-28 | phase-07-final, `S10` |
| 57 | The pipe tool reaches further than native Select: it assigns at up to 4.9 pt from the line, where Select picks at up to 2.1 pt (hold 3 read the two as equal, D4-47). Align `Pick::LINE_APERTURE` (`core/pick.rb`) with Select's reach. Ed, 2026-11-28: pass with a note, no code before the archive | phase-07-final, `M13e` |
| 58 | `M13e`'s UI polish mediums: the Recirculation bar's unit labels sit about 90 px from their fields; the assign bar wraps and moves the tables under it; the By Hot Water System totals clip their last column (Recirc. h/day); Piping groups' "Pipes" reads 0 for a group that holds unassigned lines; the Make Piping group dialog does not say it removes the Face the lines close | phase-07-final, `M13e` (private review) |
| 59 | `M14f`'s UI polish mediums: the unlinked-group finding doubles its noun, "Ducting group Ducting group 2" (`features/ducting/findings.rb`, and the group-in-Zone finding beside it); the Face notice wraps over the subtab row; nothing before Make says a Face will go; "Ducts" reads 0 for a freshly made group | phase-07-final, `M14f` (private review) |
| 60 | The Thermal Bridge Types table's Used length reads a dash for types that have Edges until the Schedule loads, and a repaint reverts a loaded 0 to the dash | phase-07-final, `T05` (private review) |
| 61 | `T05`'s other UI polish mediums: the success notice covers the title and primary action at 420 pt; the narrow table hides every value column; a missing psi-value shows a plain dash, not the amber `?`; the stale-edit bubble hides the next row | phase-07-final, `T05` (private review) |
| 62 | `M05`'s and `M07`'s UI polish mediums: the pressed IP/SI choice turns solid teal while focused (kit rule order in `base.css`); the Serves refusal shows twice and its page notice covers the subtabs; the heater type-change dialog enables its commit with every required field empty; a one-row Systems table scrolled sideways hides half its row | phase-07-final, `M05`, `M07` (private reviews) |
| 63 | Manage Levels: an unfocused long Level name is clipped at the field edge with no ellipsis | phase-07-final, `ZO-H1` |
| 64 | Case text: `UXR-COLOUR` says "by Escape or Stop" without naming the control; Stop is the Assembly header's paint glyph ("Click to stop painting"), not a menu item as the private recipe guessed; `T04`'s and `T08`'s labels still say a shared roof Edge is "counted twice", where API 1.20 (WT-23) counts it once and Ed accepted that on 2026-11-28. Ledger lines 334 and 335 say the labels are reworded in this evidence PR; the change was held back because a label change can stale the rows just recorded, so a rerun must read the clauses as count-once until the labels move. For `T08`, the coincident Edge counts once with no warning, while the sill line and the Model-root Edge still warn | phase-07-final, `UXR-COLOUR`, `T04`, `T08` |
| 65 | The open Libraries dialog keeps the providers it read at load after the stored library setup changes outside it; seen only through a labelled store write, not a user path | phase-07-final, `HGUI` |
| 66 | The "library setup cannot be read" notice stays in the Export library form after Reset until dismissed | phase-07-final, `HGUI` |
| 67 | Native acceptance tooling: computer use cannot drive macOS Save and Open panels or the folder picker, so those clauses need Ed at the mouse; and typing over the Save panel's preselected base name keeps its hidden ".hbjson", so select all first. Record both in the native acceptance docs | phase-07-final, `HGUI` |
| 68 | Native acceptance tooling: Edit > Make Group is greyed with one Group selected, so wrapping a single Zone needs a helper Edge selected with it (as `M15` did) | phase-07-final, `M15` |
| 69 | Agent guide gaps the `M15` agent sessions (eight families) reported: the family recipes do not name `ph_composer.mechanical.locate` or say an equipment record has no geometry, so Locate opens a panel table; there is no single-record read (a full read is `list` with `ids`); update results echo no values; whether a single-value edit needs a preview is unstated; the operation sequence counting across clients that share a token is unexplained; a Piping or Ducting group has no editable value besides its link and no Locate of its own (only a run's, through `runs.locate`); the per-Edge assignment id a guarded assign needs comes from the selection read, so an agent selects with `runs.locate` first, though `groups.list` and the schedules give group and run values without it; writing a subset of a run's Edges splits the run; `runs.locate` advances the revision (by 2 for ducting). Group metadata is row 27 | phase-07-final, `M15` (private transcripts) |
| 70 | `make rbz-check` checks the archived bytes against the archived manifest and the source file names, not their content, so an archive built before a source edit that kept the file names passes. Have it refuse an archive older than its sources; until then the footprint check is `make rbz && make rbz-check` | Codex review of `01c212b5`, 2026-11-28 |
| 71 | ACCEPTANCE's "Agent workflow coverage" asks M15's sessions to exercise unassigned, unreadable, unavailable-extension, orphaned and copied objects through the installed connection; the final sitting's sessions ran the per-family round trip the `M15` label asks and none of those. Ed, 2026-11-28: not blocking. The `M15` case label is the gate, and those paths have offline coverage from the agent-workflows cases | Codex review of #608, 2026-11-28 |

## Review

A Sonnet adversarial read of the diff against this stage document and M15, every added claim checked against the
code and the cited evidence: no factual error in the documents or the counts; 8 findings. Fixed before the gate: the
P4-15 ledger row, roadmap rows 4.5 and 4.6 without their owed host cases, the roadmap's PR range and #590, the heat
pump product section not saying a missing record blocks, the stale split's rule unstated, and the gate logs uncited
(this section's table). Left: a pre-existing stale sentence in STATUS "State" (P4-08 to P4-14 as stubs), not this
stage's; and "neither names the other" for piping and ducting, true of `src/` and now stated in EXTENSIBILITY.
Codex gpt-6.2-sol cycle 1 on `54c5544a` (PR #591): 6 P2, 3 P3, all fixed in `aa5e1efa` (M15's climate, expected values and dependency paths; the METr tree, duct list and Spaces rows and the per-Segment shared item; when the heat pump blend is omitted and what blocks; every case asking for the same HBJSON; the pinned path count; `capacity` at P4-08; the past-tense planning lines), each thread answered. The fixes are documentation and ledger only, so no second cycle ran.

## Not run

The integrated host run (step 2) and every host case; the Design System re-sync (not needed: no CSS or kit part
changed); a Windows or SketchUp 2023 check; METr.

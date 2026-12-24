# Building versions: status

DATE: 2026-12-13
STATUS: BV-S3 done (#759–#762); Ed deferred BV-S4 to BV-S6 to a later session on 2026-12-24
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

## Current state

PRD and mockup drafted 2026-12-11 after an interview that settled the name and five more scope decisions
(BV-01 to BV-12 in [DECISIONS.md](DECISIONS.md)). Ed's review the same day settled BV-13 to BV-33. The
four host spikes in [SPIKES.md](SPIKES.md) ran on 2026-12-11 with no crash
([results](evidence/host-spikes.md)): records on the Group work, and Undo recovers an exploded version in
full. PRD, PLAN, MEASUREMENT and RESEARCH were then rewritten from the decisions, and the mockup gained
its eighth journey, Building Segment settings in a version.

Writing them turned up four questions no decision covered (BV-Q11 to BV-Q14). Ed answered them the same
day, each as recommended (BV-34 to BV-37), and PRD and PLAN were reconciled. The mockup grew to ten
journeys: the lost bar keeps a list of the other versions, and Zones outside the building and a native
copy each have a journey. BV-36 raised one more question, BV-Q15, answered as BV-38: Make Zone is refused
while no version is active. No decision row is open.

Ed's click-through began the same day with the tab bar. The mockup was redrawn on the shipping panel's
shell, and he chose the Version row under the tab bar (BV-39) and kept the Schedule sub-tabs where they
are (BV-40). Journeys 1 to 3 are accepted (BV-41, BV-42, BV-44). On journey 3 he asked for a cue in the SketchUp
window at the Model root, decided as a corner-tick overlay (BV-43). On journey 4 he made a Type that a Locked version uses read-only (BV-45) and accepted it (BV-46).
Journeys 5 and 6 are accepted (BV-47, BV-48). On journey 7 the leave confirmation gained a choice for the
loose Zones (BV-49), and he accepted it (BV-50). Journeys 8 to 10 are accepted (BV-51 to BV-53), which completes the click-through.

Nothing is implemented. BV-S0 measured today's build on 2026-12-11 ([results](MEASUREMENT.md#results-2026-12-11),
[evidence](evidence/bv-s0-baseline.md)), with the fixture from [#741](https://github.com/ph-composer/ph-composer-skp/pull/741),
merged 2026-12-12 as `24e441ba`. One Group of depth costs nothing measurable, a version adds less than the building's own
bytes, and hidden versions cost the viewport nothing. On today's build every read grows with the number of
versions, and the Windows read, with the export walk, preflight and panel refresh that run it, is already too
slow at one building: 4.5 s per edit at 30 Zones and 46 s at 200, growing with the Window Units in the file
and with those sharing a wall plane, which every version does. That Windows cost has since been fixed on
main ([#742](../../../archive/windows-read-neighbour-cost/README.md)): large-root `units.all` about 40 s to 2.0 s and the export walk to 1.6 s, with the same results.
BV-S0's reads were run again on main the same day ([results](MEASUREMENT.md#reads-on-main-after-742),
[evidence](evidence/bv-s0-main.md)), with the same results as BV-S0 on every file. The Windows read and export
walk now grow in step with the versions. Preflight and the panel refresh after an edit are now the slowest
reads, at 8.0 s and 7.8 s for one large building. They grow faster than the versions, 13 and 16 times with 10
medium versions, mostly in the Spaces and Programs preflights.
Large was built with 1 and 2 versions only, since one copy's repair took 18.7 minutes.

| Stage | Scope | State |
| --- | --- | --- |
| BV-S0 | Baseline measurements on today's build, with the building inside a Group | Measured 2026-12-11, reads re-run on main after #742 the same day; fixture merged (#741); limits set 2026-12-12 (BV-56). Done |
| BV-S1 | Host checks, the Duplicate recipe and its timing, a throwaway prototype, the owed native gestures and Scene check, and the host-record rows (BV-54) | Done 2026-12-12 ([results](evidence/bv-s1-host-checks.md)), merged to main as [#749](https://github.com/ph-composer/ph-composer-skp/pull/749): every check answered, the host record brought up to date. BV-24 and BV-37 returned to Ed (settled 2026-12-12 as BV-57 and BV-58) |
| BV-S2 | Scope and homes: the versions index, a home per record kind, the walk filter, identity inside a version | Done 2026-12-12 ([PR #753](https://github.com/ph-composer/ph-composer-skp/pull/753), [#754](https://github.com/ph-composer/ph-composer-skp/pull/754), [#755](https://github.com/ph-composer/ph-composer-skp/pull/755), [#756](https://github.com/ph-composer/ph-composer-skp/pull/756), build `301b9b0957f9`; [evidence](evidence/bv-s2-host-measurement.md)): `model.entities` guard test, API 1.125–1.126, live SketchUp parity & HBJSON equality verified; 10-version reads/export/preflight and `large` `solve_apply` (`30.7 s → 4.93 s`) hold `BV-56`; `medium-v10` `panel_e2f` runloop overhead deferred to [#750](https://github.com/ph-composer/ph-composer-skp/issues/750) |
| BV-S3 | The Building Group: first Zone, adoption, Duplicate, Switch, Delete, Locked, Scene correction, native copy finisher, and the lost-version watch | Done 2026-12-13 ([PR #759](https://github.com/ph-composer/ph-composer-skp/pull/759), [#760](https://github.com/ph-composer/ph-composer-skp/pull/760), [#761](https://github.com/ph-composer/ph-composer-skp/pull/761), [#762](https://github.com/ph-composer/ph-composer-skp/pull/762), API `1.127`–`1.129`, build `b0e6f4633ff3`; [evidence](evidence/bv-s3-host-measurement.md)): `adopt_outside` and `duplicate` HBJSON parity, First Zone & root adoption, Switch/Locked/Delete + 1-Undo, `SceneWatch` (`BV-57`), `LossWatch` (`Rebuild`/Switch/DiscardLost), `large-v1` Duplicate `15.90 s` (`< 30 s`), `large-v2` Switch Ruby op `0.78 s` (`10.07 s` full panel gated by [#750](https://github.com/ph-composer/ph-composer-skp/issues/750)), and 9-file BV-S2 regression parity verified; interactive native Copy/Paste gesture owed for BV-S4 sitting |
| BV-S4 | The two-row tab bar with the Version row, switcher, Manage versions and the other screens | Requested |
| BV-S5 | Shared-Type warning, copy for this version, Replace Assembly | Requested |
| BV-S6 | Extension and agent reads, export of a named version | Requested |
| BV-S7 | Comparison of two versions | Deferred, moved to [#967](https://github.com/ph-composer/ph-composer-skp/issues/967) |

## Owed after the review

Empty since 2026-12-11. The review settled BV-13 to BV-33; PRD, PLAN, MEASUREMENT and RESEARCH were
brought up to date the same day, and the mockup left the table when Ed finished the click-through
(BV-39 to BV-53). The two host rows that remained were moved into BV-S1 by BV-54, since BV-S0 depends
on neither:

- The four native gestures and the Scene-change check ([SPIKES.md](SPIKES.md#outcome)). Run in BV-S1's
  sitting with Ed on 2026-12-12 ([results](evidence/bv-s1-host-checks.md#part-2-the-native-gestures)).
- Folding [the spikes' rows](evidence/host-spikes.md#proposed-rows-for-the-host-record) into
  `context/SKETCHUP_HOST_BEHAVIOR.md`, after a clean rerun of the re-lock reading. Done in BV-S1 with its own
  rows, after Ed read them. The spike script itself
  was reviewed (four P3 findings, each declined on its thread as hardening beyond the runs as made) and merged to
  main on 2026-12-12 as `bfd33d34` ([#739](https://github.com/ph-composer/ph-composer-skp/pull/739)).

An empty table authorizes nothing by itself: each stage still needs Ed's yes.

## Next step

BV-S0 is done: Ed set the limits on 2026-12-12 as drafted from the reads on main (BV-56, completing BV-31).
The [Limits](MEASUREMENT.md#limits) table gives each limit, the reading beside it, and whether it holds
today. Preflight and the panel refresh at 200 Zones (8.0 s and 7.8 s) are named as already too slow and moved
to their own bug, [#748](https://github.com/ph-composer/ph-composer-skp/issues/748); Solve (31 s) is named. The fixture PR,
[#741](https://github.com/ph-composer/ph-composer-skp/pull/741), merged on 2026-12-12.
BV-S1 is scoped in [HOST-CHECKS.md](HOST-CHECKS.md): a bridge-only part, then one sitting at the Mac. Ed gave
his go on 2026-12-12 and answered BV-Q16 as BV-55: the compatibility floor moves to SketchUp 2026, where SP-2
already answered check 11.

BV-S1 is done ([results](evidence/bv-s1-host-checks.md)). Duplicate passes every native reading on 2, 30 and 200 Zones, the copy alone
reads as its source on the 2-Zone baseline, and the large file takes 14.8 s. `#748` Stage 1 also merged to main
([PR #752](https://github.com/ph-composer/ph-composer-skp/pull/752), `c2b3f107`), bringing `large-v1` aggregate
preflight from 8.11 s to 3.74 s (`spaces.export_preflight` 2.88 s → 1.24 s, `programs.export_preflight` 2.59 s → 1.39 s,
100% parity) and `medium-v10` Spaces preflight from 5.14 s (20.2×) to 1.87 s (linear 10.6×); the remaining
`< 2 s` panel-refresh refactor (`web_receive_ms` 3.07 s + `windows.units` 1.79 s) moved to [#750](https://github.com/ph-composer/ph-composer-skp/issues/750)
and shared Model-walk reuse to [#751](https://github.com/ph-composer/ph-composer-skp/issues/751), done 2026-12-23
(`large-v1` aggregate preflight 3.36 s → 2.59 s).

BV-S2 is done (merged to main in [#753](https://github.com/ph-composer/ph-composer-skp/pull/753), [#754](https://github.com/ph-composer/ph-composer-skp/pull/754), [#755](https://github.com/ph-composer/ph-composer-skp/pull/755), and [#756](https://github.com/ph-composer/ph-composer-skp/pull/756); host parity and `BV-56` measurements on `301b9b0957f9` recorded in [bv-s2-host-measurement.md](evidence/bv-s2-host-measurement.md)).

BV-24 and BV-37 settled 2026-12-12 ([DECISIONS.md](DECISIONS.md#decided-by-ed-for-bv-s3-2026-12-12)):
- **BV-24 (`BV-57`, Option A):** After a Scene change (`percent_done >= 1.0`), only if version visibility disagrees with the active mark, restore version visibility in its own named, non-transparent operation (`transparent: false`, clearing Redo rather than joining the prior Undo entry).
- **BV-37 (`BV-58`, transparent + Option 1):** Finish a native copy immediately on drop in a deferred transparent operation (`transparent: true`, joining `"Copy"`/`"Paste"` so one Undo removes both), hiding and locking the copy; post-drop Move-tool distance/array typing is accepted as not applying, and the no-hide/lock host reading is closed as unnecessary.

BV-S3 is done (merged to main in [#759](https://github.com/ph-composer/ph-composer-skp/pull/759), [#760](https://github.com/ph-composer/ph-composer-skp/pull/760), [#761](https://github.com/ph-composer/ph-composer-skp/pull/761), and [#762](https://github.com/ph-composer/ph-composer-skp/pull/762); API `1.127`–`1.129`; SketchUp `26.1.188` build `b0e6f4633ff3` host acceptance, lifecycle timings, and BV-S2 regression check recorded in [bv-s3-host-measurement.md](evidence/bv-s3-host-measurement.md)). Interactive native Copy/Paste gesture remains owed for a native sitting (covered offline in `tests/building_versions_watchers_and_recovery_test.rb` and for drop semantics in BV-S1).

Next step:
- **`BV-S4`**, deferred by Ed on 2026-12-24 with BV-S5 and BV-S6; confirm the go when it resumes (the two-row tab bar with the Version row, switcher, Manage versions, corner-tick overlay, root/lost/outside banners, and export filename).

Note for BV-S4 and release: copying the open version leaves the edit path inside the hidden, locked source; a locked Group cannot be opened by double-click or moved natively, so a version locked while closed cannot be entered. BV-S3 is not released without BV-S5.

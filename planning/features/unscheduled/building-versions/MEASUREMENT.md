# Building versions: file size and speed

DATE: 2026-12-11
STATUS: Plan, brought up to date with BV-13 to BV-33 on 2026-12-11. The first run (BV-S0) was measured on 2026-12-11 and its reads run again on main after #742 the same day; the limits were set on 2026-12-12 (BV-56). Every SketchUp run needs Ed's yes first
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

## The question

How much does each added version cost, and does an inactive version cost anything?

A full copy is expected to add its own size to the file. An inactive version should cost close to
nothing in the panel, because a read can skip its Group. Windows should copy cheaply, since every Unit
of a Type shares one drawing.

Two costs are new with the review. Every building now sits one Group deep (BV-13), so the one-version
file is itself a change from today's. And Duplicate is not a plain copy (BV-19): it makes every nested
level unique and rewrites every stored path, and that has not been timed at any size.

There is reason to look early. In [the December panel work](../../../native-acceptance/evidence/full-panel-refresh-cost-2026-12-03.md),
one panel refresh on 167 Zones took 527 ms of Ruby, and that record says its inventory reads still grow
with the Model. Ten versions of a building that size is 1,670 Zones.

## Test files

Synthetic, under gitignored `_private/host/`. Three sizes cover a house, a small
apartment building and a large one.

| Size | Zones | Each with |
| --- | --- | --- |
| Small | 3 | Classified Faces, solved pairs, 12 windows, 6 Spaces |
| Medium | 30 | The same per Zone, plus 10 Ventilators, ducts and pipes |
| Large | 200 | The same per Zone, plus 60 Ventilators, ducts and pipes |

Every building sits in a Building Group with a storey Group between it and its Zones, as the
[spike fixture](evidence/host-spikes.md#how-the-fixture-was-built) did. Each size is built with 1, 2, 5
and 10 versions: twelve files. One version is the baseline. Each size also has a control with the same
building at the Model root, as today's files have it, so the cost of the extra depth is read once.

Each Building Group carries the records a version will own (BV-18): its Building Segments, Levels and
equipment, written through the record store by the fixture script. The spikes measured 80 such records
at about 1.5 KB and 1.5 ms to read, the same on a Group as on the Model, so these are counted but not
expected to matter.

[The existing fixture](../../../../tools/hostkit/INTERACTION_PERFORMANCE.md#synthetic-geometry-lanes) builds
42, 167 or 250 boxes and has few windows or Spaces. It would need these sizes, fuller Zones, the two
Groups of depth and a versions count. That is a small tools change, part of BV-S0.

## What to measure

| Measure | How | Why |
| --- | --- | --- |
| File size | Bytes on disk after save and reopen | The cost of a full copy |
| Save and open time | Timed in the host, three runs each | The delay users notice first |
| One Group of depth | Every read below, on the one-version file against its root-level control | BV-13 puts every building in a Group |
| Each table read | Zones, Faces, Spaces, Windows, Thermal bridges, Shading, Piping, Ducting, timed one by one | Shows which read ignores the version |
| Panel refresh | Pointer-up to current frame, with the existing probe | What the user feels on each edit |
| Export walk and preflight | Timed, with entity counts | Should match the one-version file |
| Solve adjacencies | Preview and apply, in one version | Must not grow with the number of versions |
| Duplicate | Each step of the recipe below, and the commit, with counts of Groups made unique and paths rewritten | BV-19 leaves its cost unmeasured |
| Switch and Delete | From click to a current panel (BV-S3 on) | New waits this feature adds |
| Edit of a shared Type | The lookup of which versions use it, direct and through other records, on each write and on opening its page (BV-S5 on) | BV-45 makes a Type read-only when a Locked version uses it, so every edit asks |
| Orbit and selection | Frame times with inactive versions hidden and locked | Hidden geometry may still slow the view |
| Memory | SketchUp's resident memory after open, and after ten switches | Large files, and leaks. The copy of a version's records kept for Rebuild (BV-22) is part of it |

Report medians with the spread. Record the build, SketchUp version, machine and file hashes, as the
[interaction guide](../../../../tools/hostkit/INTERACTION_PERFORMANCE.md) asks.

## First run: today's build

It needs no product change. Build each size inside a Building Group, then copy the Group in the file
until there are 2, 5 and 10, and hide all but one. Each copy is made unique at every level first. A Ruby
copy leaves the nested Groups shared with the original
([host spikes](evidence/host-spikes.md#sp-1-records-on-the-group)), and a file with shared definitions
would understate a full copy. Before any number is taken the script checks that no Group definition has
more than one instance.

It answers file size, save, open, memory and navigation for good, because those depend on geometry. It
also gives the **worst case** for reads: today's build has no filter, so every set is read. The gap
between that and the one-version baseline is what the filter has to save.

It cannot measure Switch. Three cautions:

- Today's build treats the same id in two Groups as a copy, so its copy repair gives each copied Zone
  new ids and removes its adjacency pairs. The files are still right for size and read times, which
  depend on geometry and counts. Time Solve in one set only.
- That repair is today's cost, not Duplicate's. BV-19 removes id repair from Duplicate, so its time is
  recorded on its own line and is not a forecast.
- A version's own records are written by the fixture script, since today's build keeps them on the Model.

### Results, 2026-12-11

SketchUp 26.1.188 on a MacBook Pro (M1 Max, 64 GB, macOS 26.7.1); `ph_composer` 0.2.0a5, build
`d018196dab09` from `2b4cf1fc7b26`; fixture and driver from [#741](https://github.com/ph-composer/ph-composer-skp/pull/741)
at `5d02fe25`. Medians of three runs. Every table, range and file hash is in
[the BV-S0 evidence](evidence/bv-s0-baseline.md). Today's reads have no filter, so with several
versions they read every set.

| Measure | Small (3 Zones) | Medium (30 Zones) | Large (200 Zones) |
| --- | --- | --- | --- |
| File size, one version | 185 KB | 284 KB | 874 KB |
| File size, each added version | +10 KB | +102 KB | +656 KB (2 versions) |
| Save, 1 and 10 versions | 74 and 84 ms | 81 and 134 ms | 124 ms, and 187 ms with 2 |
| Open, 1 and 10 versions | 157 and 301 ms | 309 ms and 2.1 s | 1.3 s, and 2.8 s with 2 |
| One Group of depth (one version against its root-level control) | within 11 ms | within 3.5% on walk, preflight, panel, Windows and Solve | within 3.5% on the same |
| Zones, Faces, Spaces reads, 1 and 10 versions | 5 to 14 ms; 24 to 82 ms | 32 to 99 ms; 219 ms to 1.2 s | 251 to 819 ms; 400 ms to 1.7 s with 2 |
| Windows read, 1, 2, 5, 10 versions | 132 ms, 458 ms, 2.7 s, 10.4 s | 4.0 s, 16.6 s, 99.7 s, not run | 41.8 s, and 167 s with 2 |
| Export walk, 1 and 10 versions | 132 ms and 11.1 s | 4.0 s; 16.1 s with 2 | 42.6 s |
| Preflight, 1 and 10 versions | 188 ms and 11.4 s | 4.7 s; 18.0 s with 2 | 47.7 s |
| Panel refresh after an edit (Ruby edit to last frame), 1 and 10 versions | 214 ms and 11.1 s | 4.5 s; 16.6 s with 2 | 45.9 s |
| Solve on one version, preview and apply, 1 and 10 versions | 3 and 17 ms; 28 and 125 ms | 89 and 727 ms; 1.6 and 8.6 s | 3.2 and 28.9 s; 9.6 and 64.6 s with 2 |
| Viewport redraw, versions hidden; locked | 1.9 ms; 2.6 and 1.7 ms with 10 | 9.9 ms; 9.7 and 9.8 ms with 10 | 62 ms; 65 and 65 ms with 2 |
| Memory after open, 1 and 10 versions (blank file 572 to 589 MB) | 589 and 597 MB | 595 and 686 MB | 679 MB, and 726 MB with 2 |
| Today's copy repair per copy (not Duplicate's cost) | 0.3 to 1.2 s | 24 s to 2.0 min | 18.7 min |
| Duplicate (BV-S1's prototype, today's watchers kept off) | 0.5 s (30 Zones) | 14.4 to 14.8 s (200 Zones) | ([BV-S1](evidence/bv-s1-host-checks.md#check-2-3-and-13-duplicate-end-to-end)) |
| Switch, Delete, shared-Type lookup | Not measured: BV-S3 and S5 | | |

Large was built with 1 and 2 versions only: one copy's repair took 18.7 minutes and grows with each
version. Windows reads past 100 s ran once, and the walk, preflight and panel refresh, which run that
read, were not run on those files.

**Since fixed on main** ([#742](../../../archive/windows-read-neighbour-cost/README.md)): the Windows read on large-root went from about 40 s to 2.0 s and the
export walk to 1.6 s, with the same results. The paragraph below is BV-S0's reading of the build it measured.
Its reads were run again on main the same day: see [reads on main](#reads-on-main-after-742).

**Already too slow on today's build, with no versions.** The Windows read tests each Window Unit against
every other one in the file, with a full overlap test against those on its own wall plane: 4.0 s at 360
Units and 42 s at 2,400, with 60 to a plane. The export walk, preflight and every panel refresh after an
edit run it, so a 200-Zone building waits 46 s after each edit. Solve applies in 29 s at 200 Zones. A
version stands on the original's planes, so a second one about quadruples the Windows read and everything
that runs it, until BV-S2's filter reads one version. Moved onto planes of their own, the nine copies in
the small 10-version file read in 1.7 s instead of 11.1 s.

### Reads on main, after #742

The same thirteen files and reads on main's build `b6cf631786be` (from `68610d0f`), with the same driver,
on 2026-12-11. Medians of three runs; the BV-S0 figure follows in brackets. Every read answered the same
rows, records and findings as in BV-S0. Size, save, open, memory and the viewport were not run again: they
depend on geometry, and BV-S0's figures above stand. Every table and range is in
[the re-run's evidence](evidence/bv-s0-main.md).

| Measure | Small (3 Zones) | Medium (30 Zones) | Large (200 Zones) |
| --- | --- | --- | --- |
| One Group of depth (one version against its root-level control) | within 5 ms | within 5.4% on walk, preflight, panel, Windows and Solve; table reads within 7% | within 10% on the same (panel 9.7% slower, Solve apply 9.0% faster); Ducting read 13% slower (37 ms) |
| Zones, Faces, Spaces reads, 1 and 10 versions | 3 to 10 ms; 19 to 92 ms | 31 to 105 ms; 240 ms to 1.3 s | 253 to 847 ms; 403 ms to 1.9 s with 2 |
| Windows read, 1, 2, 5, 10 versions | 30, 70, 149 and 269 ms (132 ms to 10.4 s) | 306 ms, 604 ms, 1.5 s, 3.1 s (4.0 s to 99.7 s with 5) | 2.0 s, and 4.4 s with 2 (41.8 s, 167 s) |
| Export walk, 1 and 10 versions | 28 and 229 ms (132 ms, 11.1 s) | 259 ms and 2.7 s (4.0 s) | 1.7 s, and 3.7 s with 2 (42.6 s) |
| Preflight, 1 and 10 versions | 77 and 756 ms (188 ms, 11.4 s) | 986 ms and 12.8 s (4.7 s) | 8.0 s, and 20.5 s with 2 (47.7 s) |
| Panel refresh after an edit, 1 and 10 versions | 99 and 796 ms (214 ms, 11.1 s) | 837 ms and 13.6 s (4.5 s) | 7.8 s, and 21.1 s with 2 (45.9 s) |
| Solve on one version, preview and apply, 1 and 10 versions | 3 and 19 ms; 31 and 133 ms | 97 and 821 ms; 1.8 and 9.8 s | 3.4 and 30.7 s; 10.2 and 69.2 s with 2 |

**The Windows read no longer dominates.** With 10 versions it is 10 times the one-version read, in step
with the versions, and so is the export walk.

**Preflight and the panel refresh are now the slowest reads.** At one large building they take 8.0 s and
7.8 s. With 10 medium versions they take 13 and 16 times the one-version file's, faster growth than the
versions'. Timed one contributor at a time ([split](evidence/bv-s0-main.md#preflight-by-contributor)), most
of that growth is in two preflights:

- Spaces: 254 ms at one medium building and 5.1 s with 10, twenty times.
- Programs: 337 ms and 3.8 s.

At one large building the Spaces, Programs and Windows preflights take 2.9, 2.7 and 1.4 s of the 8.0 s. The
panel refresh tracks preflight within 15% but was not split by handler. Solve was outside #742 and did not
change: apply takes 31 s at one large building.

### BV-S2 results, 2026-12-12

Measured on `main` (`ph_composer` `0.2.0a5`, build `301b9b0957f9` from `e72f62908ba7`, after [#753](https://github.com/ph-composer/ph-composer-skp/pull/753)–[#756](https://github.com/ph-composer/ph-composer-skp/pull/756)) in SketchUp 26.1.188 on stamped copies of the BV-S0 fixture (`small`, `medium`, `large`, 3 runs each). Full tables, ranges and live functional parity results are in [the BV-S2 evidence](evidence/bv-s2-host-measurement.md).

| Measure | Small (`root` / `v1` / `v10`) | Medium (`root` / `v1` / `v10`) | Large (`root` / `v1` / `v2`) |
| --- | --- | --- | --- |
| Zones, Faces, Spaces reads | 4.9 to 9.8 / 4.1 to 11.4 / 8.3 to 14.4 ms | 35.3 to 102.2 / 32.7 to 105.4 / 34.9 to 113.2 ms | 258.1 to 789.8 / 263.6 to 816.4 / 273.9 to 840.7 ms |
| Windows read | 28.1 / 38.3 / 42.0 ms | 295.5 / 302.6 / 325.2 ms (+7.5%) | 2,185.6 / 2,092.0 / 2,267.2 ms (+8.4%) |
| Export walk | 30.8 / 41.5 / 39.8 ms | 271.0 / 268.7 / 275.5 ms (+2.5%) | 1,720.3 / 1,784.1 / 1,932.9 ms (+8.3%) |
| Preflight | 52.1 / 67.0 / 65.7 ms | 536.0 / 567.9 / 584.1 ms (+2.9%) | 3,712.3 / 3,896.5 / 3,946.0 ms (+1.3%) |
| Panel snapshot (`snapshot_ms`) | 63.7 / 65.6 / 62.2 ms | 562.9 / 561.3 / 628.5 ms (+12.0%; +6.4% on prior build) | 3,875.5 / 4,016.8 / 4,246.8 ms (+5.7%) |
| Panel edit-to-frame | 105.9 / 123.1 / 126.5 ms | 822.6 / 837.8 / 989.1 ms (+18.1%; [#750](https://github.com/ph-composer/ph-composer-skp/issues/750)) | 7,157.9 / 7,881.3 / 8,336.7 ms (+5.8%) |
| Solve, preview and apply | 2.6 & 17.2 / 2.7 & 18.1 / 2.6 & 16.5 ms | 97.0 & 244.9 / 94.5 & 239.4 / 109.1 & 303.9 ms | 3,489.5 & 4,636.2 / 3,575.2 & 4,929.6 / 3,463.5 & 4,788.5 ms |

- **All reads, export walk and preflight hold `BV-56` across 10 versions.** Inactive versions add zero rows, findings or export records, and parity checks confirmed exact canonical HBJSON equality (`small-root` vs `small-v1`) and zero findings when V1 and V2 hold identical IDs (`small-v2`).
- **`large` Solve apply dropped 6.2×** (`30.7 s` → `4.93 s` on `large-v1`, `4.79 s` on `large-v2`) after batching full-pair `FaceRecordStep` updates ([#756](https://github.com/ph-composer/ph-composer-skp/pull/756)) and indexing Face resolution.
- **Residual `medium-v10` deltas:** `solve_apply` moved `+64.5 ms` (`+26.9%`, `14.5 ms` over the `+50 ms` floor on a `239.4 ms` baseline); `panel_snap` variance moved `+67.2 ms` (`+12.0%`, vs `+6.4%` on build `0a1f6b10bff6`); and `panel_e2f` moved `+151.3 ms` (`+18.1%`). Detaching 100% of `ContainerWatch` (`4,123` groups) and `Zones::Names` (`300` zones) observers shifted `medium-v10` `panel_e2f` by only `17.1 ms` (`976.1 → 959.0 ms`), showing the remaining `~95 ms` sits inside SketchUp 26's native runloop/commit/redraw cost across `Snapshot::Build`'s `SECTION_BUDGET` yields ([tracked under `#750`](https://github.com/ph-composer/ph-composer-skp/issues/750)).

### BV-S3 results, 2026-12-13

Measured on `main` (`ph_composer` `0.2.0a5`, build `b0e6f4633ff3` from `6defe85e170f`, after [#759](https://github.com/ph-composer/ph-composer-skp/pull/759)–[#762](https://github.com/ph-composer/ph-composer-skp/pull/762)) in SketchUp 26.1.188 across lifecycle operations (3 runs each), 10-switch memory, and all 9 BV-S2 benchmark stems. Full tables, ranges, pre- vs post-#762 numbers, and acceptance results are in [the BV-S3 evidence](evidence/bv-s3-host-measurement.md).

| Operation | Small (`small-v1` / `small-v10`) | Medium (`medium-v1` / `medium-v10`) | Large (`large-v1` / `large-v2`) |
| --- | ---: | ---: | ---: |
| Duplicate (`v1 -> v2`, 0 shared defs) | 56.6 ms | 632.6 ms | 15,900.7 ms (`15.90 s`) |
| Switch Ruby op (`MutationScope` `0.3 ms` on large) | 12.6 ms | 118.0 ms | 781.0 ms (`472.7 ms` in SketchUp `commit_operation`) |
| Switch to-last-frame (with panel open) | 147.7 ms | 1,254.2 ms | 10,072.4 ms (`4,381.1 ms` snapshot + `4,295.2 ms` web receive, [#750](https://github.com/ph-composer/ph-composer-skp/issues/750)) |
| Delete (1 version removed) | 39.1 ms | 1,793.7 ms | 14,755.5 ms (`erase_entities` of 2,721 nested Groups) |
| 10-switch resident memory delta | - | +6.4 MB (`657,728 -> 664,288 KB`) | +35.7 MB (`730,112 -> 766,704 KB`) |

- **Rollback-scope optimization ([#762](https://github.com/ph-composer/ph-composer-skp/pull/762)):** Removing recursive `EntityScope.new([])` hashing across all versions cut `medium-v10` Switch Ruby time from `740.2 -> 118.0 ms` (`-84.1%`), 10-switch RSS growth from `+175,344 -> +6,560 KB` (26.7x), and `large-v2` Switch Ruby time from `1,462.7 -> 781.0 ms`.
- **BV-S2 regression check:** All 9 benchmark files remained consistent with BV-S2 (`large-v2` export walk `1,862.9 ms` (`-3.6%`), preflight `4,040.2 ms` (`+2.4%`), `panel_e2f` `8,360.4 ms` (`+0.3%`); `medium-v10` vs `medium-v1` export walk `+9.4%`, preflight `+9.5%`, `panel_snap +3.7%`, `panel_e2f +7.1%`).

## Timing Duplicate

Duplicate is timed as the recipe BV-19 describes, run as a development script on the medium and large
files, before any product code exists:

1. Copy the Building Group.
2. Make the copy, and every Group nested in it, unique, level by level.
3. Write the Building Group's dictionaries on the copy, since a Ruby copy carries none
   ([host spikes](evidence/host-spikes.md#sp-1-records-on-the-group)).
4. Rewrite every stored path through the copy, the adjacency pairs' among them.

Each step is timed inside one operation, and the commit separately. The copy repair that today's build
then runs on the copy is deferred until after the commit, so it stays out of these numbers; it is timed
as the caution above says. The script also counts the Groups made unique and the paths rewritten, so the
time can be read per Zone.

BV-S1 ran it on 2026-12-12, three fresh runs on each of BV-S0's one-version files, after its native
readings passed ([results](evidence/bv-s1-host-checks.md#check-2-3-and-13-duplicate-end-to-end)): 498 to 518 ms on `medium-v1` (411 Groups
made unique, 108 endpoints rewritten) and 14.4 to 14.8 s on `large-v1` (2,721 Groups, 720 endpoints). Make
Unique is 90% of the large time, 4.9 ms a Group, and the commit another 9%. That is under the 30 s limit, so
Duplicate's route stands.

## Limits

Set by Ed on 2026-12-12 as drafted from the reads on main (BV-56, completing BV-31). A read under about
0.5 s moves by tens of milliseconds between runs, so each relative limit also allows 50 ms.

| Measure | Limit | Measured on main (BV-S2 `301b9b0957f9`, after #753–#756) | Meets it today |
| --- | --- | --- | --- |
| Any read, export or preflight of the one-version file | Within 10% or 50 ms of its root-level control, whichever is larger | Small within 10.2 ms; Medium within 5.9% (`windows` +2.4%, `preflight` +5.9%, `panel_e2f` +1.8%, `solve_apply` -2.2%); Large within 10% on walk, preflight, `panel_snap`, Windows and Solve (`panel_e2f` +10.1%, `piping` +20.5 ms, `ducting` +35.6 ms) | Yes (`panel_e2f` on large sits on the 10.1% line) |
| Any read, export, preflight or Solve with 10 versions | Within 10% or 50 ms of the one-version file. It applies from BV-S2, whose walk filter makes it true | `medium-v10` vs `medium-v1`: Small 14/14 pass; Medium reads, export walk (+2.5%), preflight (+2.9%) and solve preview (+14.6 ms) pass; `solve_apply` 239.4 → 303.9 ms (+64.5 ms / +26.9%). Large `v2` vs `v1` all pass (Solve -2.9%) | Holds on reads/export/preflight/small; `medium-v10` `solve_apply` +14.5 ms past the 50 ms floor |
| Panel refresh after an edit, with versions | The same rule: within 10% or 50 ms of the one-version file, from BV-S2 | Small passes (+2.8%); Large `v2` vs `v1` passes (+5.7% snap, +5.8% e2f); Medium `panel_snap` 561.3 → 628.5 ms (+12.0%; +6.4% on prior build) and `panel_e2f` 837.8 → 989.1 ms (+18.1%, native SketchUp yield overhead) | Residual `panel_e2f` runloop overhead deferred to [#750](https://github.com/ph-composer/ph-composer-skp/issues/750) |
| File size | Under 1.1 times the one-version size, per added version | BV-S0, not run again: 0.05 (small), 0.36 (medium) and 0.75 (large) times per added version | Yes |
| Switch, large | Under 2 s, from the click to a current panel | BV-S3 (`b0e6f4633ff3`): Switch Ruby op `781.0 ms` (`0.78 s`); full `switch_to_last_frame_ms` `10,072.4 ms` (`4,381.1 ms` `snapshot` + `4,295.2 ms` `web_receive` from [#750](https://github.com/ph-composer/ph-composer-skp/issues/750)). Medium `1,254.2 ms` (`118.0 ms` Ruby) | Ruby op yes (`0.78 s < 2 s`); click-to-panel awaits [#750](https://github.com/ph-composer/ph-composer-skp/issues/750) |
| Duplicate, large | Under 30 s, with progress shown | BV-S3 (`b0e6f4633ff3`): `15,900.7 ms` (`15.90 s`, range `15.00–16.00 s`, 0 shared defs). Progress UI is BV-S4's to wire | Yes (`15.90 s < 30 s`); progress bar is BV-S4 |

**Already too slow, with one building and no versions.** These are today's costs, not the versions', and no
limit above gates them:

- **Preflight and the panel refresh after an edit**: measured 8.0 s and 7.8 s at 200 Zones after `#742`.
  `#748` Stage 1 ([PR #752](https://github.com/ph-composer/ph-composer-skp/pull/752)) cut `large-v1` aggregate
  preflight to 3.74 s (`spaces.export_preflight` 2.88 s → 1.24 s, `programs.export_preflight` 2.59 s → 1.39 s) and
  `medium-v10` Spaces preflight to 1.87 s (linear 10.6×) and preflight overall to 5.42 s (linear 10.0×); `#748` is
  closed. The remaining `< 2 s` panel-refresh target (`BV-56`: `web_receive_ms` 3.07 s + `windows.units` 1.79 s) moved to
  [#750](https://github.com/ph-composer/ph-composer-skp/issues/750), and shared Model-walk reuse
  to [#751](https://github.com/ph-composer/ph-composer-skp/issues/751), done 2026-12-23 (3.36 s → 2.59 s).
- **Solve**: apply takes 31 s at 200 Zones, unchanged by #742. Not yet a packet; Ed decides whether it is one.

## Watching it

Results go in `evidence/` in this packet. The run is repeated after BV-S2, S3 and S4, and before any
release that changes a Model walk. Comparing with the previous run's table is part of each stage's
acceptance.

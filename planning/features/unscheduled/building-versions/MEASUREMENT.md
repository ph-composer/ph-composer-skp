# Building versions: file size and speed

DATE: 2026-12-11
STATUS: Plan, brought up to date with BV-13 to BV-33 on 2026-12-11. The first run (BV-S0) was measured on 2026-12-11; its limits await Ed (BV-31). Every SketchUp run needs Ed's yes first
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
| Duplicate, Switch, Delete, shared-Type lookup | Not measured: BV-S1, S3 and S5 | | |

Large was built with 1 and 2 versions only: one copy's repair took 18.7 minutes and grows with each
version. Windows reads past 100 s ran once, and the walk, preflight and panel refresh, which run that
read, were not run on those files.

**Since fixed on main** ([#742](../../../bugs/windows-read-neighbour-cost/README.md)): the Windows read on large-root went from about 40 s to 2.0 s and the
export walk to 1.6 s, with the same results. The paragraph below is BV-S0's reading of the build it measured,
and BV-S0's reads have not been run again on main.

**Already too slow on today's build, with no versions.** The Windows read tests each Window Unit against
every other one in the file, with a full overlap test against those on its own wall plane: 4.0 s at 360
Units and 42 s at 2,400, with 60 to a plane. The export walk, preflight and every panel refresh after an
edit run it, so a 200-Zone building waits 46 s after each edit. Solve applies in 29 s at 200 Zones. A
version stands on the original's planes, so a second one about quadruples the Windows read and everything
that runs it, until BV-S2's filter reads one version. Moved onto planes of their own, the nine copies in
the small 10-version file read in 1.7 s instead of 11.1 s.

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

The recipe has not run end to end. Whether glued windows and protected Volumes survive step 2 is a
BV-S1 check ([PLAN.md](PLAN.md#stages)), and the timing runs in the same sitting, after that check
passes. If the large file takes minutes, Duplicate's route returns to Ed.

## Limits

Ed sets these from the first run's numbers (BV-31). A starting point, with what BV-S0 measured beside it.
None is decided:

| Measure | Proposed limit | BV-S0 on today's build |
| --- | --- | --- |
| Any read or export of the one-version file | Within 10% of its root-level control | Within 3.5% on medium and large; small reads within 11 ms |
| Any read or export with 10 versions | Within 10% of the one-version file | 7 to 12 times on medium with 10; Windows read 25 times with 5 (no filter yet) |
| Panel refresh | No slower than the one-version file, within noise | 3.7 times with 2 medium versions; the one-version file itself takes 4.5 s (medium) and 46 s (large) |
| File size | Under 1.1 times the one-version size, per version | 0.05 (small), 0.36 (medium) and 0.75 (large) times per added version |
| Switch, large | Under 2 seconds | Not measurable until BV-S3 |
| Duplicate, large | Under 30 seconds, with progress shown | Not measured until BV-S1; today's Ruby copy and make-unique took 13.4 s for the second large version |

## Watching it

Results go in `evidence/` in this packet. The run is repeated after BV-S2, S3 and S4, and before any
release that changes a Model walk. Comparing with the previous run's table is part of each stage's
acceptance.

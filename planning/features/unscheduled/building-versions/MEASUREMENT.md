# Building versions: file size and speed

DATE: 2026-12-11
STATUS: Plan, brought up to date with BV-13 to BV-33 on 2026-12-11. Nothing has been measured beyond the host spikes. Every SketchUp run needs Ed's yes first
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

Ed sets these from the first run's numbers (BV-31). A starting point:

| Measure | Proposed limit |
| --- | --- |
| Any read or export of the one-version file | Within 10% of its root-level control |
| Any read or export with 10 versions | Within 10% of the one-version file |
| Panel refresh | No slower than the one-version file, within noise |
| File size | Under 1.1 times the one-version size, per version |
| Switch, large | Under 2 seconds |
| Duplicate, large | Under 30 seconds, with progress shown |

## Watching it

Results go in `evidence/` in this packet. The run is repeated after BV-S2, S3 and S4, and before any
release that changes a Model walk. Comparing with the previous run's table is part of each stage's
acceptance.

# Building versions: file size and speed

DATE: 2026-12-11
STATUS: Plan. Nothing has been measured. Every SketchUp run needs Ed's yes first. Predates BV-13: the one-version baseline now sits inside a Building Group
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: none (local planning draft)

## The question

How much does each added version cost, and does an inactive version cost anything?

A full copy is expected to add its own size to the file. An inactive version should cost close to
nothing in the panel, because a read can skip its Group. Windows should copy cheaply, since every Unit
of a Type shares one drawing.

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

Each is built with 1, 2, 5 and 10 versions: twelve files. One version is the baseline.

[The existing fixture](../../../../tools/hostkit/INTERACTION_PERFORMANCE.md#synthetic-geometry-lanes) builds
42, 167 or 250 boxes and has few windows or Spaces. It would need these sizes, fuller Zones and a
versions count. That is a small tools change, part of BV-S0.

## What to measure

| Measure | How | Why |
| --- | --- | --- |
| File size | Bytes on disk after save and reopen | The cost of a full copy |
| Save and open time | Timed in the host, three runs each | The delay users notice first |
| Each table read | Zones, Faces, Spaces, Windows, Thermal bridges, Shading, Piping, Ducting, timed one by one | Shows which read ignores the version |
| Panel refresh | Pointer-up to current frame, with the existing probe | What the user feels on each edit |
| Export walk and preflight | Timed, with entity counts | Should match the one-version file |
| Solve adjacencies | Preview and apply, in one version | Must not grow with the number of versions |
| Duplicate, Switch, Delete | From click to a current panel (BV-S3 on) | New waits this feature adds |
| Orbit and selection | Frame times with inactive versions hidden | Hidden geometry may still slow the view |
| Memory | SketchUp's resident memory after open, and after ten switches | Large files, and leaks |

Report medians with the spread. Record the build, SketchUp version, machine and file hashes, as the
[interaction guide](../../../../tools/hostkit/INTERACTION_PERFORMANCE.md) asks.

## First run: today's build

It needs no product change. Build each size, then copy all its Zones inside the file until there are 2,
5 and 10 sets, put each set in its own Group and hide all but one.

It answers file size, save, open, memory and navigation for good, because those depend on geometry. It
also gives the **worst case** for reads: today's build has no filter, so every set is read. The gap
between that and the one-version baseline is what the filter has to save.

It cannot measure Duplicate or Switch. Two cautions:

- The copied sets have no adjacency pairs, so time Solve in one set only.
- Copying 200 Zones nine times also runs the copy repair nine times. Time that too. If it takes
  minutes, Duplicate needs a different route.

## Limits

Ed sets these after the first run (BV-Q4). A starting point:

| Measure | Proposed limit |
| --- | --- |
| Any read or export with 10 versions | Within 10% of the one-version file |
| Panel refresh | No slower than the one-version file, within noise |
| File size | Under 1.1 times the one-version size, per version |
| Switch, large | Under 2 seconds |
| Duplicate, large | Under 30 seconds, with progress shown |

## Watching it

Results go in `evidence/` in this packet. The run is repeated after BV-S2, S3 and S4, and before any
release that changes a Model walk. Comparing with the previous run's table is part of each stage's
acceptance.

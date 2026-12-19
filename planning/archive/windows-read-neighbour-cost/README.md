# Windows read: every Unit's findings test every other Unit

DATE: 2026-12-11
STATUS: Complete (2026-12-19). All stages merged to `main` and host-verified on SketchUp 26.1.188: Stage 1 (`1c48390c`, [PR #743](https://github.com/ph-composer/ph-composer-skp/pull/743)), Stage 3 (`c3e0c562`, [PR #744](https://github.com/ph-composer/ph-composer-skp/pull/744)), swap Scope A (`68610d0f`, [PR #745](https://github.com/ph-composer/ph-composer-skp/pull/745)), and Stage 2 (`7cac3fb75`, [PR #918](https://github.com/ph-composer/ph-composer-skp/pull/918)). Issue [#742](https://github.com/ph-composer/ph-composer-skp/issues/742) closed.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#742](https://github.com/ph-composer/ph-composer-skp/issues/742)

## Defect

The Windows read (`ph_composer.windows.units.all`) and the Windows export assessment test each Window Unit's
outline against every other Unit in the file. Their time grows with Units × Units, and grows again with the
Units that share a wall plane. On SketchUp 26.1.188, BV-S0 ([evidence](../../features/unscheduled/building-versions/evidence/bv-s0-baseline.md))
measured these times with no versions in the file:

| File | Window Units | Units to a wall plane | `units.all` | Export walk | Preflight | Panel refresh after an edit |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| medium-root | 360 | 60 | 3.9 s | 4.0 s | 4.6 s | 4.4 s |
| small-v10 | 360 | 180 | 10.4 s | 11.1 s | 11.4 s | 11.1 s |
| large-root | 2,400 | 60 | 42.3 s | 42.5 s | 49.4 s | 46.0 s |

A version standing on the original's planes adds to both counts, so without the version filter (BV-S2) one
more version takes the large read to 167 s.

## Evidence

**Two loops, one pattern.** Each path below builds every Unit's world outline once, then runs one
`Placement::Fit.check!` for each Unit against all the others:

- **The read:** `units/actions.rb` `unit_row` → `State.findings` → `State.hosted` → `Fit.check!`. The panel's
  Windows snapshot section is this query (`declarations/units.rb`), and so is `units.list`, whose page of
  rows each test the whole file. `units/areas.rb` reads it through `request.query`.
- **The export assessment:** `export_assessment.rb` `validate_host` → `Fit.check!`. The export walk
  (`Export::Collection.build`, through the Apertures contributor) and the preflight (`export.rb`
  `preflight`) run it. Neither calls `units.all`.

Inside `Fit.check!`, `conflict?` (`placement/fit.rb`) runs a plane-distance test on each other outline. For
the outlines on the Unit's host plane it then projects them and runs `Polygons.overlap?`. That costs about
0.14 ms per pair: up to nine sample points against each polygon, plus sixteen edge-pair tests. The plane test
stops at the first point off the plane, but it is still `Units` × `Units` calls.

**Offline cost model.** A pure-Ruby model on Ruby 3.2.2 ran the same `Plane`, `Fit.check!` and `State.hosted`
logic on the BV-S0 fixture's layout. Zones are 12 m × 6 m in rows of ten, with six Windows of 1.5 m on each
long wall, sill at 0.65 m. Each scenario has one deliberate overlap. The model reproduces the host times:

| Scenario | Units, to a plane | Model, today | Host `units.all` | Hash copy of `others` alone |
| --- | --- | ---: | ---: | ---: |
| small-v10 | 360, 180 | 11.2 s | 10.4–11.1 s | 15 ms |
| small-v10, copies moved off-plane | 360, 18 | 1.4 s | 1.7 s | 15 ms |
| medium-root | 360, 60 | 4.0 s | 3.9 s | 15 ms |
| medium-v2 | 720, 120 | 15.8 s | 16.6 s | 60 ms |
| large-root | 2,400, 60 | 36.7 s | 42.3 s | 0.66 s |

The neighbour check is therefore nearly all of the read at 360 Units and about 87% of it at 2,400. The
remaining 5.6 s at 2,400 Units, about 2.3 ms per Unit, is the read's per-Unit work outside the check, which
the model leaves out. It is not yet split (stage 0). It likely includes `DefinitionIndex.read`,
`DefinitionPlan.build` and `DefinitionGeometry.matches?`. Each runs once in `ReadContext#polygon` and again
in `State.findings`, beside the host read and `primary`.

The model's scripts are synthetic and kept with the session notes. Stage 1 turns their layout into the
index's tests.

### Stage 0 on the host

Each file was opened in a fresh SketchUp 26.1.188 process (Ruby 3.2.2) on the installed build
`d018196dab09`, commit `2b4cf1fc7b26`: the last change under `src/`, the build BV-S0 measured. The file
hashes match BV-S0. Reads only, nothing saved. First each call ran unwrapped. Then the read and the
preflight each ran once more with timing wrappers prepended on the methods below. Times are inclusive, and
each wrapper adds its own cost (the profiled read took 43.4 s against 39.7 s unwrapped). Raw lines,
driver and probe are in [evidence/s0/](evidence/s0/).

| Call, unwrapped | medium-root (360 Units) | large-root (2,400) |
| --- | ---: | ---: |
| `units.all` | 3.90–4.00 s, 3 runs | 39.7 s |
| Every contributor's preflight | 4.59–4.63 s, 3 runs | 49.0 s |
| Export walk | 4.01–4.18 s, 3 runs | 41.8 s |

| Phase of `units.all`, profiled | Calls (large) | medium-root | large-root |
| --- | ---: | ---: | ---: |
| Whole read | 1 | 4,112 ms | 43,410 ms |
| `Fit.check!` | 2,400 | 3,814 ms | 39,293 ms |
| of which `Polygons.overlap?` | 141,600 | 3,114 ms | 23,181 ms |
| `Actions.primary` (`DefinitionIndex.resolve`) | 2,400 | 33 ms | 1,299 ms |
| `DefinitionGeometry.matches?` | 4,800 | 96 ms | 693 ms |
| Every outline (`Actions.polygons`) | 1 | 79 ms | 471 ms |
| `ReadContext#host` | 2,400 | 49 ms | 425 ms |
| `Plane.new`, `WorldGeometry.map`, `DefinitionIndex.read`, `DefinitionPlan.build`, `Occurrences.all` | | 76 ms | 545 ms |

| Phase of the preflight, profiled | medium-root | large-root |
| --- | ---: | ---: |
| Whole preflight | 4,657 ms | 48,169 ms |
| `ExportAssessment#run` | 3,903 ms | 41,552 ms |
| `ExportAssessment#validate_host` | 3,771 ms | 38,176 ms |
| of which `Fit.check!` | 3,751 ms | 37,158 ms |
| `validate_definition`, `Thermal.calculate`, `prepare_outlines` | 54 ms | 425 ms |
| The rest of `ExportAssessment#run`, not wrapped | 78 ms | 2,951 ms |
| Other contributors' preflights | 754 ms | 6,617 ms |

What this shows:

- **The neighbour check is 93% of the read on medium-root and 91% on large-root.** In the preflight it is
  81% and 77%.
- **Two smaller costs also grow faster than the Units:**
  - `Actions.primary` resolves each Unit's Type definition through `DefinitionIndex.resolve`, which scans
    every definition in the file (`matching_definition`). That is once per Unit, not once per Type: 0.09 ms
    a call at 360 Units, 0.54 ms at 2,400.
  - The unwrapped remainder of `ExportAssessment#run` grows 38 times for 6.7 times the Units.
    `validate_record`'s nested-Unit check is the one loop there that compares each Unit with every other
    (`@units.any? { ... @snapshot.contains?(other, entry) }`). That attribution is inferred from the
    scaling, and stage 1's rerun confirms it.
- **Other contributors' preflights take 6.6 s on large-root.** That is outside the Windows feature and this
  issue.

**Parity baseline.** Canonical-JSON SHA-256 of the `units.all` value, the preflight findings and both
Windows export sections, recorded on four files:

- medium-root, large-root and small-v10;
- the pilot's stacked small-v2, where each copy stands on the original. All 72 of its Units read
  `window.overlap`, and the walk refuses with it.

Hashes were identical across repeated runs and between the unwrapped and profiled runs.

## Root cause

Both paths hand `Fit.check!` an unfiltered list of every other outline. `Fit` is a pure single-Unit check: it
must work for Place, Rehost, Snap and the batch steps, which pass their own lists. Nothing narrows the list to
the outlines that could conflict.

## Proposed correction

### An outline index, built once per read

Add `Placement::OutlineIndex`, a pure class beside `Fit` in `features/windows/placement/`:

- **Build:** `OutlineIndex.new({ key => polygon_m })`. Each outline's axis-aligned box, padded by 1 mm,
  is entered in a uniform grid of 2 m cells. A box spanning more than a set number of cells, from a scaled
  Unit or a very large outline, goes on a short list that every query checks. Cell enumeration stays bounded.
- **Query:** `near(polygon_m, except: key)` returns the outlines whose padded box meets the padded box of
  `polygon_m`, leaving out `key`.

**Why no finding can change.** `conflict?` is true only when the other outline lies within `QUANTUM_M` of the
host plane, and its projection overlaps the candidate's with positive area or a proper edge crossing. A point
in both projections lifts to a point in each outline's convex hull. The two lifts differ only along the
normal, by at most 2 × `QUANTUM_M` (2 µm). Each outline's box holds its convex hull, so the two boxes come
within 2 µm of each other, and with 1 mm of padding they intersect. An outline the index leaves out
therefore makes `conflict?` false. `Fit.check!` raises `window.overlap` on `any?`, so the order of the
outlines it receives does not matter. `WorldGeometry.map` already refuses non-finite coordinates, so every
box is finite.

### Where it is used

1. **The read.** `Actions.list` and `detail` build the index in place of the `polygons` hash. It holds the
   same `read_polygon` outlines, keyed by path. `State.findings` takes `neighbours:` in place of
   `existing_polygons_m:`: a callable from the outline being tested to the outlines to test it against, by
   default none. The query uses the outline `State.hosted` tests, built from the Type's plan, because that
   can differ from the `read_polygon` outline (the generated-plan branch in `ReadContext#polygon`). The
   index excludes the Unit itself by path. Its other caller, `return_to_host.rb`'s `left?`, passes no
   neighbours today and keeps the default.
2. **The export assessment.** `prepare_outlines` builds the index from `@outlines`. `validate_host` asks
   for `near(mapped.outer_polygon_m, except: entry.path)` in place of the `reject` over every outline.
3. **The definition lookup.** `Actions.list` resolves each Type's primary definition once per read, not
   once per Unit: a hash from Type id to `primary(model, type_id)`. Same Model, same read, same answer.
4. **The nested-Unit check.** `ExportAssessment` keeps a set of the assessed Units' paths. A Unit is
   nested when any proper prefix of its path is in the set: the same test as `GeometrySnapshot#contains?`,
   in time proportional to the path's depth.

`Fit.check!`, `State.findings` codes and repairs, every result schema, the snapshot section and HBJSON stay
as they are. The output contract is unchanged, and no golden file should move.

**Query box.** The query box is the tested outline, not its host Face. On the model, the host Face's box
returned the five other Units on the wall each time and took 2.4 s at 2,400 Units. The outline's box took
0.47 s, with the same findings.

### Expected effect

| Scenario | Model, today | Model, indexed | Same findings |
| --- | ---: | ---: | --- |
| small-v10 (360, 180 to a plane) | 11.2 s | 0.07 s | yes |
| medium-root (360, 60) | 4.0 s | 0.07 s | yes |
| large-root (2,400, 60) | 36.7 s | 0.47 s | yes |
| Large building, ten copies side by side (24,000) | not run | 4.8 s | (no baseline) |

On the host, from stage 0's phases, with the indexed neighbour check taken from the model:

| Call | medium-root, now → estimated | large-root, now → estimated |
| --- | --- | --- |
| `units.all` | 3.9 s → about 0.4 s | 39.7 s → about 3 s |
| Export walk | 4.0 s → about 0.3 s | 41.8 s → about 2 s |
| Preflight | 4.6 s → about 1 s | 49.0 s → about 8 s, 6.6 s of it other contributors |

The panel refresh after an edit (BV-S0: 4.4 s and 46 s) loses the read's share, so it would be about 1 s
and 9 s. Stage 1 measures all four.

**What the index does not solve for versions.** Side-by-side copies, as in the fixture, cost linear time once
indexed. Co-located versions, which BV plans, overlap each other Unit for Unit, so every Unit would read
`window.overlap` against its own copy. The BV-S2 version filter must scope a read's outlines to the one
version it reads. That is a correctness need, independent of this fix.

## Stages

| Stage | What | Needs |
| --- | --- | --- |
| 0 | **Done 2026-12-11.** Host timing and parity capture. One read-only run in a fresh SketchUp process on the installed build, on medium-root and large-root. It times `units.all`, the preflight and the export walk, with a prepended timing wrapper splitting `Fit.check!`, the rest of `State.findings`, `ReadContext#polygon`, `ReadContext#host` and `DefinitionIndex`. It also records a SHA-256 of each result's canonical JSON, the "before" side of parity, adding small-v10 and a stacked-copies file where every Unit overlaps. No saves. Per the `ph-composer-native-acceptance` skill | Ed's yes, given 2026-12-11 |
| 1 | **Merged to main** 2026-12-12 as `1c48390c`, [PR #743](https://github.com/ph-composer/ph-composer-skp/pull/743) (Ed's go 2026-12-11; CI green on Ruby 2.7.2 and 3.2.2). `make ci` passed. Review approved with one P3, fixed in `b8976048`. Host parity passed on that head ([stage 1 on the host](#stage-1-on-the-host)). **The index and the two lookups (PR).** `Placement::OutlineIndex` used by the read and the export assessment; the per-read definition lookup; the nested-Unit path set; tests below. Rerun stage 0's driver on the new build for parity and times. Through `pr-loop`, no `--merge` | Ed's go |
| 2 | **Merged to main** 2026-12-19 as `7cac3fb75`, [PR #918](https://github.com/ph-composer/ph-composer-skp/pull/918); native SketchUp 26.1.188 parity (18/18), timing and live panel UI verification passed ([stage 2 on the host](#stage-2-on-the-host)). **The remaining per-Unit floor.** `Placement::HostFrame`, scalar `Plane`/`Polygons`/`OutlineIndex`, `WorldGeometry.parse_transform` and per-read / per-assessment deduplication (`ReadContext`, `State`, `Actions`, `ExportAssessment`). | Complete |
| 3 | **Merged to main** 2026-12-12 as `c3e0c562`, [PR #744](https://github.com/ph-composer/ph-composer-skp/pull/744) (Ed's go 2026-12-11, Convert and the host run included; Ed's merge request 2026-12-12). CI green on Ruby 2.7.2 and 3.2.2. Review (Gemini fallback from Codex) found three items, all fixed in `2043cbb2`. Host parity passed ([stage 3 on the host](#stage-3-on-the-host)): large-root Type change 239 s → 1.6 s. The swap residual is diagnosed ([below](#the-swap-residual-after-stage-3)); Scope A merged 2026-12-12 as `68610d0f` ([PR #745](https://github.com/ph-composer/ph-composer-skp/pull/745)), large-root swap 9.4 s → 1.4 s ([on the host](#scope-a-on-the-host)). Scoped 2026-12-11 ([stage 3](#stage-3-batch-mutations)): one outline inventory and one `OutlineIndex` per step, queried by each row's planned outline; the Type change maps each outline once; Convert, the same shape without the copy, is proposed for the same PR. Model: large-root Type change about 7 min → about 1 s, same findings. One PR through `pr-loop`, then a host parity run. **Batch mutations.** `swap_type`, `reset_to_type`, the Type change in `changes.rb` and the Type retargeter copy every other outline into each row (`DeepCopy` in `swap_step.rb` and `type_change_step.rb`). Each row's fit check then tests all of them: rows × Units again. A Type change across a large building pays this. The Type change also re-maps every neighbour's outline per row. The step descriptor carries each row's copy into the proposal digest. Single-Unit actions (Place, Rehost, Flip, Restore, Return) build the list once and stay linear | Ed's go |

## Verification

- **Invariant test (`tests/window_placement_outline_index_test.rb`).** Seeded generated pairs, covering
  tilted and vertical planes; other outlines at 0.9 and 1.1 × `QUANTUM_M` off the plane; edge contact,
  corner contact, containment, coincidence and proper crossing. For every pair where
  `Fit.check!(host, a, existing_polygons_m: [b])` raises `window.overlap`, `near(a)` returns `b`. Plus the
  oversize list and `except:`.
- **Parity in the existing suites.** `window_unit_actions_test.rb` and `window_export_test.rb` keep their
  overlap cases. One added case each puts a far Unit on the same plane, which is not tested, beside an
  overlapping one, which still reads `window.overlap`.
- **Host parity (after stage 1).** Run [evidence/s0/s0.sh](evidence/s0/s0.sh) on the new build on the four
  files. The hashes of `units.all`, the preflight and both Windows export sections must equal the
  [stage 0 capture](evidence/s0/) on every file, and the times are recorded beside it.
- `make ci` on the final diff.

## Stage 1 on the host

PR #743 at `b8976048`, built as `b105d2dcf3c7` and installed in SketchUp 26.1.188. The driver, the files and
the procedure are stage 0's; its probe adds `OutlineIndex#near`, `ReadContext#outline_index` and
`ReadContext#primary_definition`. Medians are from three runs on medium-root and one run on the others.
Raw lines and the comparison are in [evidence/s1/](evidence/s1/).

| File | Call | Stage 0 | Stage 1 | Result hashes |
| --- | --- | ---: | ---: | --- |
| medium-root | `units.all` | 3,931 ms | 279 ms | match |
| | Preflight | 4,591 ms | 903 ms | match |
| | Export walk | 4,034 ms | 256 ms | match |
| large-root | `units.all` | 39,656 ms | 1,984 ms | match |
| | Preflight | 48,972 ms | 7,815 ms | match |
| | Export walk | 41,751 ms | 1,631 ms | match |
| small-v10 | `units.all` | 10,538 ms | 271 ms | match |
| | Preflight | 11,456 ms | 714 ms | match |
| | Export walk | 10,976 ms | 243 ms | match |
| Pilot, stacked small-v2 | `units.all` | 282 ms | 92 ms | match: 72 `window.overlap` |
| | Preflight | 344 ms | 159 ms | match |
| | Export walk | 255 ms, refused `window.overlap` | 66 ms, refused `window.overlap` | match |

What this shows:

- **Parity.** The canonical-JSON hashes of the `units.all` value, the preflight findings and both Windows
  export sections equal stage 0's on all four files.
- **The read.** On large-root, the profiled read's `Fit.check!` fell from 39,293 ms to 399 ms. The read is
  now spread across linear per-Unit work: `DefinitionGeometry.matches?` 576 ms, every outline 488 ms and
  the host read 368 ms. `primary_definition` ran once per Type.
- **The export assessment.** `ExportAssessment#run` fell from 41,552 ms to 965 ms. That includes the
  unwrapped remainder stage 0 attributed to the nested-Unit check.
- **What is left of the large preflight.** Of its 7.8 s, about 6.7 s is other contributors' preflights,
  outside this issue.

**Restoration.** The original package was restored after the run, since the work is unmerged: build
`d018196dab09`, commit `2b4cf1fc7b26`, kept as a copy of the installed files. The installed files compare
identical to that copy, and a fresh SketchUp process loads that build. The development bridge stays
installed, as it was before.

## Stage 3: batch mutations

Scoped 2026-12-11 from the code and an offline model. Ed's go 2026-12-11, with Convert and the host run. Implemented
in PR #744; review fixed and host parity passed. Merged to main 2026-12-12 as `c3e0c562`.

### Who sends what

| Action | Caller | Step | Rows | What each row receives |
| --- | --- | --- | --- | --- |
| `units.swap_type` | `Repairs.swap_type` | `SwapStep` | The selected Units | `reads.other_polygons(:except => rows)`: every outsider's outline, one shared list |
| Type delete with a replacement | `TypeRetargeter.swap` | `SwapStep` | Every Unit of the deleted Type | The same |
| `units.reset_to_type` | `Repairs.reset_to_type` | `ResetStep` | The selected Units, plus every Unit on the primary definition when it is rewritten | `outline_inventory_m`, every Unit's outline keyed by path; the step copies the outsiders into each changed row |
| Type update that changes geometry | `Changes.type` | `TypeChangeStep` | Every Unit on the Type's primary definition | One shared outsider list per glued row |

Outsiders are the Units outside the batch. Each step copies its list into each row (`DeepCopy` in
`SwapStep#prepare_item`, `ResetStep#initialize` and `TypeChangeStep#capture_host!`). `check_fit!` then tests
each row against that copy and against every other row's planned outline.

### Diagnosis

Three terms grow with rows × Units:

1. **The fit check.** Each tested row runs `Fit.check!` against every outsider and every other row:
   rows × (Units − 1) `conflict?` calls.
2. **The per-row copy.** Each row holds its own `DeepCopy` of the outsider list (rows × outsiders), and the
   step's `descriptor` carries every copy. `Proposal#digest` copies the descriptor, walks it for temporary
   ids, writes canonical JSON and hashes it. The digest runs once at preview and up to twice at commit
   (`dispatch.rb`: the comparison with the preview's digest, then the outcome).
3. **The Type change re-maps neighbours.** `TypeChangeStep#check_fit!` calls `outline(other)`, a
   `WorldGeometry.map`, for every other row inside the row loop: rows² maps. Swap and Reset map each row
   once. This term is independent of the index; mapping once fixes it.

The caller's `other_polygons(:except => paths)` is also rows × Units, through `Array#include?` on the paths,
but it costs 0.26 s at 2,400 rows.

A commit re-runs the action handler, so each step is built twice: once at preview, once at commit.
Swap and Reset also run `check_fit!` a third time in `apply`. The Type change does not.

**Offline model.** A pure-Ruby model loads the shipped `Fit`, `HostGuard`, `OutlineIndex`, `WorldGeometry`,
`DeepCopy` and `CanonicalJson`. It runs on large-root's layout: 2,400 glued Units, 60 to a wall plane. Rows are
spread evenly through the building, and each planned outline widens a Window by 0.1 m about its centre. One
Unit beside the first row is placed to overlap it. Ruby 3.2.2. Times are for one pass:

| Rows | Outsiders a row | Fit | Per-row copy | Type change: neighbour maps | One digest | Descriptor JSON | Indexed check | Same findings |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| 240 | 2,160 | 3.4 s | 1.5 s | 1.9 s | 4.0 s | 40 MB | 0.06 s | yes |
| 1,200 | 1,200 | 17.1 s | 4.0 s | 44 s | about 11 s | about 110 MB | 0.21 s | yes |
| 2,400 | 0 | 33.1 s | 0 | about 174 s | 0 | 0 | 0.39 s | yes |

The 1,200-row digest and JSON size are scaled from 240 rows by the count of copied coordinates (17.3 million
against 6.2 million). The neighbour maps at 1,200 and 2,400 rows are scaled from a 240-row sample. "One
digest" is the descriptor copy, 1.5 s at 240 rows, plus the walk, the JSON and the hash, 2.5 s. A second
240-row run made every fifth row unglued, the overlapping row among them: same findings, same times.

Per action, preview then commit, from the model:

| Action | Today | Indexed |
| --- | ---: | ---: |
| Swap of 240 Units in 2,400 | about 25 s | under 1 s |
| Swap of 1,200 Units in 2,400 | about 90 s | about 1 s |
| Type change on large-root: one Type, 2,400 Units | about 7 min | about 1 s |

Three digests make up between a third and a half of the swap totals; the neighbour maps make up 84% of the
Type change. The
model leaves out the per-row host reads, `HostGuard.capture` and `MutationScope#capture`. They are linear and
run only on the host.

### Proposed fix

**Which outline each step tests, and when it is known.**

| Step | Tested outline | Known | Rows tested |
| --- | --- | --- | --- |
| `SwapStep` | `WorldGeometry.map(@target_plan, after_world_matrix)` | In the step, after `instance_row` re-anchors the row | Every row |
| `ResetStep` | `WorldGeometry.map(@plan, after_world_matrix)` | In the step, after `plan_row` | Changed rows; unchanged rows are neighbours only |
| `TypeChangeStep` | `WorldGeometry.map(@after_plan, after_world_matrix)` | In the step, after `instance_row` | Glued rows; unglued rows are neighbours only |

The caller knows each row's host Face but not its planned outline, because the step does the re-anchoring.
The row-against-row term is half of the fit check at 1,200 rows and all of it at 2,400, and it involves only
planned outlines. A caller-side filter cannot reach it.

**The change.**

1. **One inventory per step, not one list per row.** `SwapStep` and `TypeChangeStep` take the outsiders'
   outlines once, keyed by occurrence path, as `ResetStep` already takes `outline_inventory_m`. The callers
   build it once. Swap and the Type change keep calling `ReadContext#polygon` for each outsider, so a
   far Unit of unknown geometry still refuses `window.type_geometry_unknown` as it does today.
   `ResetStep` keeps its completeness check (`window.outlines_required`) and its refusal on an unknown
   outsider. `ReadContext#outline_index` drops unknown Units silently, so the callers do not reuse it.
   The path exclusion uses a set.
2. **One index per step.** After its rows are planned, each step maps each row's planned outline once. It
   builds one `Placement::OutlineIndex` over the outsiders' outlines and the rows' planned outlines, keyed
   by path. Each tested row calls `HostGuard.fit!(host_geometry, planned, index.near(planned, :except =>
   path))`. `apply` rebuilds the index from the step's stored inventory.
3. **The descriptor holds the inventory once.** The step's descriptor carries the outsider outlines once,
   as a list of `{ "entity_path", "outline_m" }` sorted by path. Rows carry no `other_polygons_m`.

**Why no finding changes.** The query is the tested outline, so stage 1's argument applies unchanged.
`conflict?` measures every other outline against the candidate's plane, whatever that plane comes from.
A glued row takes it from its captured host. An unglued row takes it from its own outline
(`HostGuard.fit!` builds the host from the outline), so it needs no separate filter. The `any?` makes order
irrelevant within a row. Rows are still tested in the same order, so Swap and Reset raise on the same first
row, and the Type change lists the same `blocked_units` in the same order.

**Rejected: filter by the host Face's box in the caller.** It is exact for glued rows, because `Fit` refuses
an outline outside its host before it tests overlap. But unglued rows (Swap, Reset) have no Face, and the
filter cannot reach the row-against-row term. In stage 1's model, the Face's box returned the five other
Units on the wall each time and took 2.4 s against the outline's 0.47 s.

`Fit`, `HostGuard`, every refusal code and message, `blocked_units`, the result schemas and the single-Unit
actions (Place, Rehost, Flip, Restore, Return) stay as they are.

**Convert is the same shape, without the copy.** `ConvertStep` tests each converted group against every
Unit and every group planned before it (`convert_step.rb`, `placement`): groups × Units, with no per-group
copy and no outlines in its descriptor. A large conversion pays it. The same index applies, queried by each
group's mapped outline and extended with each group as it is planned. Proposed for the same PR. Leaving it
out leaves Convert's cost as it is. `ConvertReview` refuses a rectangle over a placed Unit or another selected
rectangle before the step runs, but it tests the drawn corners. A chosen Type may be up to
`TYPE_MATCH_TOLERANCE_M` (1 mm) wider than its rectangle, and the step places the Type's outline, so the step's
check is reached there. The Convert test for that case covers a placed Unit, a far one and two planned groups. `ConvertReview`'s own check
(`check_clear!`, `crossing_indices`) is also groups × Units and groups², bounded by the 500-rectangle limit
on one conversion. It is left as a follow-up.

### What changes in the payload

- **No preview a user or agent sees.** The Outcome carries `value`, `affected`, `findings` and
  `proposal_digest`, never the step descriptor. The descriptor's only readers are `Proposal#digest` and
  `Operations::Contributions`, which compares descriptors before and after a nested contributor runs.
- **`proposal_digest` changes value** for these four actions, by design. It is opaque and round-tripped
  only from a preview to its commit in the same build. A preview made on the old build and committed on
  the new one refuses `proposal.changed`, as after any update. No test asserts a digest value, and no
  golden file holds a step descriptor or a digest.
- **What the digest covers.** It still covers every outsider's outline. The inventory is in the descriptor,
  and `native_guard` (`MutationScope#capture`) digests every occurrence's `world_transform`. So a far Unit
  moved between preview and commit, directly or through its parent, still refuses the stale preview.
- **Size.** The descriptor holds Units × 12 coordinates instead of rows × outsiders × 12: about 0.5 MB of
  JSON at 2,400 Units, against 40 MB at 240 rows today.
- **Tests that pass outlines.** `window_unit_swap_step_test.rb` and `window_unit_type_change_step_test.rb`
  pass `other_polygons_m` per row and change to the inventory. The Reset and retargeter tests keep their shape.

### Tests

- **Per step (Swap, Reset, Type change):**
  - a far same-plane outsider plus a near overlapping one still reads `window.overlap`;
  - the far one alone passes;
  - two rows that overlap each other still refuse;
  - a far outsider of unknown geometry still refuses `window.type_geometry_unknown`.
- **Unglued rows:** an unglued Swap row and an unglued Reset row overlapping an outsider still refuse.
- **Type change:** the `blocked_units` list, codes and order equal today's on a mixed case.
- **Convert:** through a chosen Type 0.5 mm wider than its rectangles, one beside a placed Unit refuses,
  one clear of it converts, and two planned groups that meet refuse.
- **Descriptor:** it carries the inventory once and no row carries `other_polygons_m`.
- The index's own exactness is already covered by `window_placement_outline_index_test.rb`.
- `make ci` on the final diff.

### Host parity

Run a stage 3 driver beside `s0.sh` (`evidence/s3/`) in a fresh SketchUp 26.1.188 process. Use copies of
medium-root and large-root from `_private/host/building-versions/bv-s0/`, never the originals. Run once on
the current main build and once on the PR build. For each file:

1. **Previews**, each recording time, status, finding codes, `blocked_units`, `affected` and the SHA-256 of
   the outcome's canonical JSON with `proposal_digest` removed. The digest is left out because it changes
   by design.
   - A Type update widening `BV window` by 0.1 m: every Unit, which passes.
   - A widening that makes neighbours overlap: a refusal, comparing `blocked_units`.
   - `units.swap_type` of every tenth Unit to a second Type. The fixture has one Type, so the driver
     creates the second in the session and never saves it. That is a write, which Ed's yes covers.
2. **One commit** of the passing Type update, then the `units.all` hash, then Undo.
3. **Quit without saving.**

Parity holds when every hash matches between the two builds. On the old build, the large-root Type change
runs about 3.5 minutes per call by the model, before the host-only work the model leaves out. The driver
allows each call 1,800 s, twice `s0.sh`'s 900 s bridge timeout. If a call still times out, the medium-root
comparison carries parity and the large-root time is recorded as a lower bound.
Then restore the installed build per the `ph-composer-native-acceptance` skill. Needs Ed's yes.

The model script (`s3_bench.rb`) and its output are kept with the session notes, not in the repository.

## Stage 3 on the host

PR #744 at `2043cbb2`, built as `b90e0109ddc2`, against main's installed build `b105d2dcf3c7` (commit
`9c220da6`; main changed only planning files since). SketchUp 26.1.188, Ruby 3.2.2, a fresh process per file
and build. The run used copies of medium-root and large-root, with file hashes equal to BV-S0's. The driver
committed one swap-target Window Type (0.9 m × 1.5 m) and committed and undid one Type change. It quit
without saving. Medians are from three runs on medium-root and one on large-root. Raw lines, driver, probe
and comparison are in [evidence/s3/](evidence/s3/).

| File | Call | Main | PR #744 | Outcome hashes |
| --- | --- | ---: | ---: | --- |
| medium-root | Type change preview, `BV window` 1.0 → 1.1 m, 360 Units | 8,181 ms | 221 ms | match |
| | Type change to 2.1 m, refused: 120 `window.overhang`, 240 `window.overlap` | 5,422 ms | 166 ms | match, `blocked_units` too |
| | `units.swap_type` of every tenth Unit (36) | 896 ms | 321 ms | match |
| | Type change commit, then Undo | 7,836 ms | 405 ms | match, `units.all` after and undone too |
| large-root | Type change preview, 2,400 Units | 239,246 ms | 1,553 ms | match |
| | Type change to 2.1 m, refused: 800 `window.overhang`, 1,600 `window.overlap` | 193,985 ms | 1,165 ms | match, `blocked_units` too |
| | `units.swap_type` of every tenth Unit (240) | 20,572 ms | 9,834 ms | match |
| | Type change commit, then Undo | 206,697 ms | 4,164 ms | match, `units.all` after and undone too |

The hashes leave out `proposal_digest`, which changes by design, and `revision`.

What this shows:

- **Parity.** Every outcome's status, code, `blocked_units` and canonical-JSON hash match between the builds
  on both files.
- **The Type change.** Before, it took about 4 minutes to preview and 3.5 minutes to commit on large-root,
  close to the offline model. It now takes 1.6 s and 4.2 s.
- **The swap stays at 9.8 s for 240 Units on large-root**, about 41 ms a row. The fit check no longer
  explains it, since the same step's Type change runs 2,400 rows in 1.6 s. Its cause, one walk of the Model
  per swapped Unit in `Repairs.targets`, is diagnosed in
  [the swap residual after stage 3](#the-swap-residual-after-stage-3).

**Restoration.** The PR is unmerged, so the original package was restored from a copy of the installed files.
That copy is build `b105d2dcf3c7`, commit `9c220da6`. The installed files compare identical to it, and a
fresh SketchUp process reads that build (`evidence/s3/out/restored-build.json`). The development bridge stays
installed, as it was before.

**Closeout after the merge.** Main's merged build was installed from `c3e0c562` as `b90e0109ddc2`. Its
installed files match `dist/ph_composer.rbz` (903 entries, no mismatches), and a fresh SketchUp process reads
build `b90e0109ddc2`, commit `c3e0c562`.

## Ruled-out hypotheses

| Hypothesis | Evidence against |
| --- | --- |
| The Group depth versions add | BV-S0: within 3.5% of the root-level control on every read |
| The per-Unit hash copy of `others` (`polygons.reject`) | 15 ms at 360 Units and 0.66 s at 2,400 in the model; quadratic but minor. The index removes it anyway |
| Units² alone, with no plane effect | small-v10 and medium-root both hold 360 Units, with 180 and 60 to a plane, and read 10.4 s against 3.9 s. Moving small-v10's copies off-plane cut its read from 11.1 s to 1.7 s |

## Alternatives considered

- **Group outlines by host plane.** `conflict?` tests the other outlines against the candidate's host plane,
  not their own. The read also includes unglued Units, which have no host. A plane key would need a
  quantization tolerance and neighbouring buckets to match `QUANTUM_M` exactly. The box index is exact by
  construction and also separates Units that share a plane but stand apart.
- **Speed up `Polygons.overlap?`.** It would only shrink the constant, at more risk to findings. Once
  indexed, few pairs reach it.

## The swap residual after stage 3

Stage 3 left `units.swap_type` of 240 Units at 9.8 s on large-root, about 41 ms a row. Ed scopes the fix.

**Run.** PR #744's build `b90e0109ddc2` (head `8b994a87`), SketchUp 26.1.188, Ruby 3.2.2, a fresh process per
file, on copies of medium-root and large-root with BV-S0's file hashes. The driver commits the swap-target
Type as stage 3's did, then previews the swap of every tenth Unit: three plain runs, one with timing wrappers,
three with the what-if below, and one more with wrappers. It quits without saving. Driver, probe and raw lines
are in [evidence/swap/](evidence/swap/); the probe loads stage 3's `evidence/s3/s3_probe.rb`, which lands with
PR #744. Afterwards the installed files compared identical to the retained copy of the original package, and a
fresh SketchUp process read build `b105d2dcf3c7` (`evidence/swap/out/restored-build.json`).

| File | Swapped Units | Units in the file | Swap preview | Walks of the Model | One walk in `Repairs.targets` | Outcome hash |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| medium-root | 36 | 360 | 379 ms | 41 | 163 ms | match |
| large-root | 240 | 2,400 | 9,379 ms | 245 | 1,346 ms | match |

Medians of three runs. The wrappers add 7% on large-root (10,056 ms profiled).

**Phases on large-root.** Times are inclusive, so an indented row is part of the row above it. Each figure is
the sum over its calls. The last two rows cut across the others: they count every walk, whoever made it.

| Phase | Calls | Now | One walk |
| --- | ---: | ---: | ---: |
| `Repairs.swap_type`, the handler | 1 | 9,998 ms | 1,322 ms |
| &nbsp;&nbsp;`Repairs.targets`, one `Occurrences.resolve` per Unit | 240 | 8,768 ms | 98 ms |
| &nbsp;&nbsp;`ReadContext#outsider_outlines` (2,160 outlines) | 1 | 454 ms | 428 ms |
| &nbsp;&nbsp;`SwapStep.new` | 1 | 516 ms | 516 ms |
| &nbsp;&nbsp;&nbsp;&nbsp;`MutationScope#capture` | 1 | 241 ms | 240 ms |
| &nbsp;&nbsp;&nbsp;&nbsp;`SwapStep#prepare_item` | 240 | 131 ms | 129 ms |
| &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;`HostGuard.capture` | 240 | 10 ms | 9 ms |
| &nbsp;&nbsp;&nbsp;&nbsp;&nbsp;&nbsp;`SwapStep#admit_type!` (240 of its calls; one more in `SwapStep.new`) | 241 | 24 ms | 20 ms |
| &nbsp;&nbsp;&nbsp;&nbsp;`SwapStep#check_fit!` | 1 | 98 ms | 98 ms |
| &nbsp;&nbsp;&nbsp;&nbsp;`DefinitionIndex.resolve` (`@index.each_key` and the target) | 2 | 1 ms | 1 ms |
| &nbsp;&nbsp;`ReadContext#host`, a writable host per glued Unit | 240 | 140 ms | 137 ms |
| `Proposal#digest` | 1 | 55 ms | 55 ms |
| `Occurrences.all`, a walk of the whole Model, every caller | 245 / 6 | 8,809 ms | 244 ms |
| `Units.read`, inside those walks | 1,254,645 / 30,726 | 6,137 ms | 175 ms |

The candidates the stage 3 note named are all small: `ReadContext#host` costs 0.6 ms a row,
`HostGuard.capture` 0.04 ms a row, the definition index loop and `admit_type!` 25 ms together,
`MutationScope#capture` 241 ms once, and `Proposal#digest` 55 ms once.

**Cause.** `Repairs.targets` resolves each chosen reference with `Occurrences.resolve`, and `resolve` walks
the whole Model (`Occurrences.all`) to find one path. A walk reads the Unit record of every container in the
file, about 5,100 on large-root. From the plain runs, a walk costs about 34 ms there ((9,379 − 1,346) / 239)
and 6 ms on medium-root. 240 Units make 240 walks.
The swap therefore grows with swapped Units × Units in the file; "41 ms a row" is large-root's walk. The Type
change never calls `targets`, which is why it previews 2,400 rows in 1.6 s.

A commit pays the same again: `Dispatch#run` calls the handler a second time before it compares digests.
This was read from the code, not measured.

**The what-if.** In the probe's process only, `Occurrences.all` answered its first walk again while
`Repairs.targets` ran. The product code was unchanged. That cut the preview from 9,379 ms to 1,346 ms on
large-root, and from 379 ms to 163 ms on medium-root, with the same outcome hash on both files.

**The same pattern elsewhere**, from every `Occurrences.all(` and `Occurrences.resolve` call in
`features/windows/`, read and not measured. Calls that resolve one Unit per action are left out.

| Caller | Walks |
| --- | --- |
| `Repairs.targets`: `swap_type`, `reset_to_type`, `remove`, `copied_identities` | one per chosen Unit, at preview and again at commit |
| `RemoveStep.new` and `RemoveStep#apply`: `remove`, and a Type delete with no replacement (`TypeRetargeter`) | one per removed Unit at preview, one per removed Unit at apply |
| `Metadata.update` and `UpdateUnitStep#apply` | one per updated Unit |
| `IdentityStep#apply` | one per repaired copy |

`SwapStep`, `ResetStep` and `TypeChangeStep` themselves walk once at plan and once at apply.

### Proposed fix

**Decision.** Ed chose Scope A on 2026-12-11. It merged to main on 2026-12-12 as `68610d0f`
([PR #745](https://github.com/ph-composer/ph-composer-skp/pull/745)); "Scope A on the host" below has its timing.
Scope B is not taken.

One walk per action, looked up by path.

- `Occurrences.index(model)` returns `all(model)` grouped by path. `Occurrences.resolve` takes an optional
  `index:` and looks the path up there; without it, it walks as now. This follows Zones'
  `resolve_face(..., :index => index)`.
- Refusals stay the same, with the same codes in the same order: `target.not_found`, `target.ambiguous`,
  `target.changed`, `target.shared_definition`, `target.locked`. The one walk still refuses a Unit record
  stored on a Group anywhere in the file, as every walk does now.
- **Scope A, the measured cost:** `Repairs.targets` builds the index once. That removes every per-Unit walk
  from swap, at preview and at commit. Expected: large-root swap preview from 9.4 s to about 1.35 s, as the
  what-if measured. Reset and copied identities lose their per-Unit walks too, but copied identities keeps one
  per copy in `IdentityStep#apply`, and remove keeps two per Unit in `RemoveStep`.
- **Scope B, the same pattern:** also `Metadata.update`, `UpdateUnitStep#apply` and `IdentityStep#apply`. Each
  apply resolves every row before it writes any, so one index per apply is safe. Remove needs more: each
  `RemoveStep` erases its Unit before the next step applies, so one index cannot serve several steps. Remove
  would need one batch step, which is a larger change.
- **Test:** one focused test. A swap of two Units and a swap of six walk the Model the same number of times,
  counted on `Occurrences.all`. The existing swap tests hold the refusals.

The 1.35 s left after Scope A has no single large term: the outsider outlines take 0.43 s (one
`DefinitionGeometry.matches?` each), `SwapStep.new` 0.52 s, six walks 0.24 s and the hosts 0.14 s. No fix is
proposed for it.

### Scope A on the host

Main at `68610d0f` (stages 1 and 3 and Scope A), built as `b6cf631786be`, against the stage 3 build `b90e0109ddc2`
measured above. Same driver and probe, same copies, SketchUp 26.1.188, a fresh process per file. The new lines
carry the `-main` suffix in [evidence/swap/out/](evidence/swap/out/).

| File | Swap preview, stage 3 | Swap preview, main | Walks of the Model | Outcome hash |
| --- | ---: | ---: | ---: | --- |
| medium-root, 36 Units | 379 ms | 170 ms | 41 → 6 | match |
| large-root, 240 Units | 9,379 ms | 1,405 ms | 245 → 6 | match |

Medians of three. Main's swap matches the what-if (1,346 ms on large-root), and the probe's what-if now changes
nothing (1,419 ms). `Repairs.targets` takes 41 ms on large-root, down from 8,768 ms. A commit was not timed.

The merged work stays installed: a fresh SketchUp process reads build `b6cf631786be`, commit `68610d0f`
(`evidence/swap/out/installed-build-main.json`).

## Stage 2: linear per-Unit floor (offline)

Implemented 2026-12-19 and merged to `main` as `7cac3fb75` ([PR #918](https://github.com/ph-composer/ph-composer-skp/pull/918); `S2-01` at `7d3da2b2`, `S2-02` at `bf61f05b7`, deep-review fixes at `608967cc`) against `origin/main` (`7903811c4`). Post-review final offline medians on Model A reached `453.8 ms` on `units.all` (3.71×) and `169.7 ms` on `ExportAssessment.call` (5.25×) with the same 22/22 SHA-256 parity. Public API schemas, panel HTML/JS, Python and golden files are unchanged.

### What changed

- **`S2-01` (pure placement and geometry hot paths):**
  - Added `Placement::HostFrame` (`features/windows/placement/host_frame.rb`) caching the `Plane`, projected
    outer loop, `min_x_m`/`min_y_m`, an axis-aligned interior fast-path rectangle (inset by `3 * TOLERANCE_M`,
    tolerating `1e-9` projection roundoff on rotated vertical walls) and lazy validated/projected `holes` so
    `window.off_host` precedence is preserved.
  - Replaced array-allocating math in `Placement::Plane` (`project`, `signed_distance_m`),
    `Placement::Polygons` and `Placement::OutlineIndex` (three-level nested cell hash, lazy hit allocation,
    insertion order preserved) with scalar loops.
  - Updated `Placement::Fit.check!`, `Fit.overlap?`, `Placement::Offsets.point` and `Offsets.from_point` to
    accept `HostFrame` (with optional `on_plane_checked:`).
  - Added `WorldGeometry::Transform` (`Data.define`), `parse_transform`, `polygon_parsed`, `map_parsed` and
    `anchor_parsed`, plus scalar `transform_point`.
- **`S2-02` (per-read and per-assessment deduplication):**
  - `Units::ReadContext`: memoizes `definition_index`, `definition_matches?` and `polygon_plan` keyed by
    `[definition.object_id, type_id, raw_stamp]` (invalidating when a stamp changes and replaying cached
    `CodedError`s), `transform(item)`, `authored_outline(item)` (only when the authored plan was used) and
    `host_frame(host)`.
  - `Units::State.findings` accepts optional precomputed `plan:`, `definition_matches:`, `host_frame:`,
    `outline_m:` and `transform:`, using `WorldGeometry.polygon_parsed` instead of `WorldGeometry.map`.
  - `Units::Actions.unit_row` and `unit_offsets` pass those cached values (building `host_frame` only when
    `host && type`, after `transform` validation).
  - `Windows::ExportAssessment`: caches parsed transforms, `[definition.object_id, type_id]` geometry checks
    (replaying errors), per-Face `HostFrame` (created only after `return unless mapped`, replaying errors),
    per-Type `Thermal.calculate` plus collected issues/errors, and per-`[type_id, element_id]` constructions;
    uses `@elements_by_type` and scalar `opposite?`.

### Offline measurements (Ruby 3.2.2)

Synthetic 200-Zone / 2,400-Unit model matching `large-root`'s layout (Model A: 400 exterior wall Faces, 6
Units/Face, 60 Units/plane) plus a 27-Unit edge-case matrix (Model B: multi-Type including 2-column and stale
all-Empty primary, rotated 37° wall, sloped 45° wall, horizontal roof, concave U-wall, holed wall, detached,
edited, unknown-Type, dangling-product, shared-ID, scaled, sheared, mirrored, off-host, unhosted, overlapping,
overhanging and edge-touching Units). One warmup + median of 5 unwrapped runs on Model A; 1 profiled run:

| Call (Model A, 2,400 Units) | `origin/main` (ms) | `S2-02` (ms) | Speedup |
| --- | ---: | ---: | ---: |
| `windows.units.all` | 1,683.7 | 473.5 | 3.56× |
| `windows.units.list` (`limit: 50`) | 464.4 | 230.2 | 2.02× |
| `windows.units.outlines` (`limit: 50`) | 427.3 | 193.0 | 2.21× |
| `windows.units.glazed_area_by_face` | 1,881.9 | 678.6 | 2.77× |
| `windows.export_preflight` | 1,035.3 | 347.8 | 2.98× |
| `ExportAssessment.call` | 890.2 | 162.3 | 5.48× |

Work counts (Model A, profiled):

| Method | `units.all` before → after | `ExportAssessment.call` before → after |
| --- | ---: | ---: |
| `DefinitionGeometry.matches?` | 4,800 → 1 (330.2 → 0.1 ms) | — |
| `DefinitionGeometry.facts_match?` | 4,800 → 1 (182.9 → 0.0 ms) | 2,400 → 1 (94.4 → 0.1 ms) |
| `DefinitionPlan.build` | 4,801 → 1 (38.1 → 0.0 ms) | 1 → 1 |
| `DefinitionIndex.read` | 2,401 → 2 (14.9 → 0.1 ms) | — |
| `FaceCapture.call` | 5,200 → 401 (123.0 → 10.8 ms) | — |
| `Plane.new` | 9,600 → 400 (374.4 → 14.1 ms) | 2,400 → 400 (96.6 → 13.9 ms) |
| `Plane#project` | 31,200 → 13,600 (109.1 → 15.4 ms) | 19,200 → 11,200 (67.8 → 11.9 ms) |
| `Plane#signed_distance_m` | 62,400 → 13,600 (143.6 → 12.8 ms) | 19,200 → 11,200 (44.6 → 10.0 ms) |
| `WorldGeometry.map` | 4,800 → 0 (161.7 → 0 ms) | 2,400 → 0 (replaced by `map_parsed`, 20.6 ms) |
| `Thermal.calculate` | — | 2,400 → 1 (67.9 → 0.0 ms) |
| `Fit.check!` | 2,400 → 2,400 (416.1 → 16.9 ms) | 2,400 → 2,400 (428.6 → 28.6 ms) |

Model B (27 edge-case Units) dropped from 24.9 ms → 8.1 ms on `units.all` and 10.9 ms → 3.3 ms on
`ExportAssessment.call`. Canonical-JSON SHA-256 hashes matched **22 / 22** across Model A and Model B
(decoding `next_cursor` and stripping the per-session random UUID on paged Model A queries).

## Stage 2 on the host

Measured on 2026-12-19 in fresh SketchUp 26.1.188 processes (Ruby 3.2.2), reads only, quitting without saving.
Compared the installed BEFORE build `aa17d763b9e5` (commit `59df8b9ccb2a`, parent of PR #918) against the
installed merged `main` AFTER build `71c13cc70db9` (commit `7cac3fb75928`, [PR #918](https://github.com/ph-composer/ph-composer-skp/pull/918)).
The driver, dynamic probe, raw JSONL logs and parity summary are in [evidence/s2/](evidence/s2/)
([parity.txt](evidence/s2/parity.txt)). Note: `s2.sh`'s `launch.head` field records the worktree running
`host_bridge.py` (`7cac3fb7`); the tested build identity on every run is recorded under `identity.build`.

Three fresh disposable synthetic `.skp` fixtures were generated under gitignored `_private/host/windows-s2/`
(because `BV-S3` wraps Zones inside a `Building` Group on `zones.make`), and all three `.skp` SHA-256 hashes
stayed unchanged before and after every run:

- **`medium-root`** (283,780 bytes, `a0a9408ca18b2cd4`): full `versions_fixture.rb` layout — 30 Zones, 180 Faces,
  360 Window Units, 180 Spaces, 10 Ventilators, 10 Ducting groups, 10 Piping groups.
- **`large-windows-2400`** (473,407 bytes, `008d9eba0ec0d021`): `large-root` Zones/Faces/Windows layout — 200 Zones,
  1,200 Faces, 2,400 Window Units (60 Units/plane), omitting Spaces and Mechanical steps.
- **`edge-findings-control`** (183,688 bytes, `5b5f285b735cd687`): 3 Zones, 36 Window Units, 2 Window Types
  (`BV window` 1-column and `BV twin` 2-column), plus deliberate `window.overlap` (2), `window.overhang` (1),
  `window.scaled` (1) and `window.unhosted` (1) findings.

### Unwrapped medians and parity (3 runs per call, fresh process per file and build)

| File | Call | BEFORE (`59df8b9ccb2a`) | AFTER (`7cac3fb75928`) | Speedup | Parity |
| --- | --- | ---: | ---: | ---: | --- |
| `medium-root` | `units.all` | 298.9 ms | 82.4 ms | 3.63× | match |
| | `units.list` (`limit: 50`, cursor normalized) | 137.6 ms | 55.2 ms | 2.49× | match |
| | `glazed_area_by_face` | 345.8 ms | 129.9 ms | 2.66× | match |
| | `windows.export_preflight` | 201.7 ms | 84.8 ms | 2.38× | match |
| | `Export.preflight_findings` | 587.7 ms | 466.2 ms | 1.26× | match |
| | `Export::Collection.build` | 264.1 ms | 133.0 ms | 1.99× | match |
| `large-windows-2400` | `units.all` | 1,891.3 ms | 416.6 ms | 4.54× | match |
| | `units.list` (`limit: 50`, cursor normalized) | 620.9 ms | 201.8 ms | 3.08× | match |
| | `glazed_area_by_face` | 2,195.4 ms | 732.5 ms | 3.00× | match |
| | `windows.export_preflight` | 1,109.4 ms | 372.5 ms | 2.98× | match |
| | `Export.preflight_findings` | 2,226.5 ms | 1,477.6 ms | 1.51× | match |
| | `Export::Collection.build` | 1,252.0 ms | 519.8 ms | 2.41× | match |
| `edge-findings-control` | `units.all` | 33.1 ms | 22.9 ms | 1.45× | match |
| | `units.list` (`limit: 50`, cursor normalized) | 47.9 ms | 24.7 ms | 1.94× | match |
| | `glazed_area_by_face` | 51.3 ms | 31.1 ms | 1.65× | match |
| | `windows.export_preflight` | 33.6 ms | 24.1 ms | 1.39× | match |
| | `Export.preflight_findings` | 73.4 ms | 81.8 ms | 0.90× | match |
| | `Export::Collection.build` | 44.6 ms | 32.1 ms | 1.39× | match |

**Parity:** `ALL MATCH (18/18 checks)` across canonical-JSON SHA-256 hashes (including `rows`, `faces`, `findings`,
`codes`, `completed`, `refused`, `windows_sections_sha256` and `findings_sha256`).

### Profiled phase breakdown (`large-windows-2400`, inclusive)

| Method | `units.all` BEFORE → AFTER | `windows.export_preflight` BEFORE → AFTER |
| --- | ---: | ---: |
| Whole call (profiled) | 1,937.8 → 474.4 ms | 1,127.3 → 398.3 ms |
| `ExportAssessment#run` | — | 1 (933.6 ms) → 1 (191.8 ms) |
| `DefinitionGeometry.matches?` | 4,800 (546.7 ms) → 1 (0.3 ms) | — |
| `DefinitionGeometry.facts_match?` | 4,800 (313.2 ms) → 1 (0.2 ms) | 2,400 (169.0 ms) → 1 (0.1 ms) |
| `DefinitionPlan.build` | 4,801 (33.4 ms) → 1 (0.0 ms) | 1 (0.0 ms) → 1 (0.0 ms) |
| `DefinitionIndex.read` | 2,401 (16.6 ms) → 2 (0.1 ms) | — |
| `FaceCapture.call` | 5,200 (137.6 ms) → 401 (13.0 ms) | 1,207 (32.0 ms) → 1,207 (28.2 ms) |
| `Plane.new` | 9,600 (343.7 ms) → 400 (14.1 ms) | 2,400 (96.8 ms) → 400 (19.8 ms) |
| `Plane#project` | 31,200 (95.5 ms) → 13,600 (12.9 ms) | 19,200 (62.3 ms) → 11,200 (13.8 ms) |
| `Plane#signed_distance_m` | 62,400 (132.0 ms) → 13,600 (11.5 ms) | 19,200 (47.9 ms) → 11,200 (10.9 ms) |
| `WorldGeometry.map` | 4,800 (151.6 ms) → 0 (0.0 ms) | 2,400 (76.6 ms) → 0 (0.0 ms) |
| `Polygons.contained?` | 2,400 (199.1 ms) → 0 (0.0 ms) | 2,400 (215.4 ms) → 0 (0.0 ms) |
| `Thermal.calculate` | — | 2,400 (66.2 ms) → 1 (0.1 ms) |
| `Fit.check!` | 2,400 (369.7 ms) → 2,400 (14.1 ms) | 2,400 (405.7 ms) → 2,400 (33.6 ms) |

### Live panel UI verification (computer-use)

Verified the installed `71c13cc70db9` panel in SketchUp 26.1.188 via Codex `gpt-6.3-astra` (`@oai/sky`), with
direct inspection of every normalized `620 × 804` screenshot (stored under gitignored `_private/host/windows-s2/cu/`)
and `host_bridge.py diagnostics --severity warning` returning `matched: 0` on both sessions:

- **`large-windows-2400`**: Zones shows `200 Zones`; Window Types shows `BV window` (`1000 mm × 1500 mm`,
  `U_w 0.787`, `U_w,installed 0.92`); Schedule shows `2400 Windows` (`BV window` count `2400`) with populated rows;
  Export preflight renders cleanly with 0 Window findings and no error banners.
- **`edge-findings-control`**: Schedule shows `36 Windows` (`BV twin` count `2`, `BV window` count `34`) with
  inline repair icons on rows 1–5; Export displays all four deliberate Window blockers (`overlap × 2`, `overhang`,
  `unhosted`, `scaled`) plus 14 Faces without an Assembly and missing climate, with both `Export HBJSON...` and
  `Export METr...` disabled.

Pre-existing cosmetic note: at the default 620 px panel width, the Schedule's rightmost `Zone` column clips
horizontally (unchanged by PR #918).

### End-of-sitting installed build and deferred note

- Merged `main` build `71c13cc70db9` (commit `7cac3fb75928`, `dist/ph_composer.rbz` SHA-256
  `393f4078267f229f03e3d4ce25dba3de9503bd2b16dd14fbccabfc263bd18cd0`) stays installed:
  `acceptance_run.py package` verified `1,045` entries, `0` mismatches, `0` extras (`matches: true`).
- A fresh SketchUp 26.1.188 process (PID `77048`, Ruby `3.2.2`) reported `extension.loaded: true` and
  `build: {"build": "71c13cc70db9", "commit": "7cac3fb75928"}`, then quit cleanly. The development bridge
  (`ph_composer_host_bridge.rb`) stays installed.
- Deferred non-blocking follow-up from PR #918 deep review (P3): compensated scalar dot product in
  `Placement::Plane` (`src/ph_composer/features/windows/placement/plane.rb`).

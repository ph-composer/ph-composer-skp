# Windows read: every Unit's findings test every other Unit

DATE: 2026-12-11
STATUS: Merged to main. Stage 1 merged 2026-12-12 as `1c48390c` (PR #743); stages 2 and 3 await Ed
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
| 2 | **The remaining per-Unit floor.** About 1.3 ms a Unit after stage 1, linear: `DefinitionGeometry.matches?` twice a Unit, the host read, two `Plane`s. Not worth a stage unless BV's limits need it | Ed decides after stage 1 |
| 3 | **Batch mutations.** `swap_type`, `reset_to_type`, the Type change in `changes.rb` and the Type retargeter copy every other outline into each row (`DeepCopy` in `swap_step.rb` and `type_change_step.rb`). Each row's fit check then tests all of them: rows × Units again. A Type change across a large building pays this. Filtering a row's list by its host Face's box is exact, because `Fit` refuses an outline outside its host before it tests overlap. The step's preview payload carries the list, though, so the change shows in previews. Single-Unit actions (Place, Rehost, Flip, Restore, Return) build the list once and stay linear | Ed scopes |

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

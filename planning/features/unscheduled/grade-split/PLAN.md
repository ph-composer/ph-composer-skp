# Split walls at grade: build plan

DATE: 2026-12-16
STATUS: GS-01 to GS-04 built; host rows GS00, GS01's Undo label, GS04 to GS07 owed. Changes are GS-D18 to GS-D53 in DECISIONS.md
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#792](https://github.com/ph-composer/ph-composer-skp/issues/792)

## What was checked

Read in the code and the [measured host behaviour](../../../../context/SKETCHUP_HOST_BEHAVIOR.md). Nothing was run
in SketchUp.

| Fact | Where | Consequence |
| --- | --- | --- |
| Make Zone suggests Ground only when the whole Face is at or below the Zone's Ground depth | `zones/faces/geometry.rb` | Every wall crossing grade starts as Outdoors |
| Solve cuts by drawing the outline of a piece as a Face, then reads what SketchUp made | `zones/adjacency/face_split.rb` | Reuse it for the part below grade |
| It refuses a Face with glued components | `FaceSplit.apply_many` | It needs a way to allow them for this caller only |
| It finds the outline's direction from the first three points | `oriented_local_points` | Wrong for an outline with an inside corner or three points in line. Use the signed area of the whole outline |
| Solve's overlap code needs convex outlines with no holes | `zones/adjacency/overlap.rb` | The grade line needs its own pure geometry |
| After a cut, components stay glued to the original Face even when they lie on the new one, and the new one is not opened | Host behaviour, "Components, glue and edge attributes" | Glue each one again |
| A line drawn across an edge splits it; both halves carry the edge's record | Same section | Thermal Bridge length is unchanged |
| A Window's host must be Outdoors | `window.host_boundary_unsupported` | No Window may end up on a Ground piece |
| The active version's lock refuses a whole write; a locked Zone refuses only itself | `core/scope.rb`, `require_writable!` | A Locked version refuses the call. A locked Zone is a wall left whole |
| Taking geometry into a version moves Zones, Spaces and line groups, and leaves other Faces at the root | `core/building_versions.rb`, `outside_entries` | A surface at the root stays there |
| A Face record with an unknown field cannot be read | `context/CONTRACTS.md`, "Geometry records" | The new field goes in the Face schema |

## Records

**Face**: one optional value, `grade`, in `FACE_VALUES`. One of:

```json
{ "exempt": true }
{ "cut_id": "grc_Ab12Cd34Ef56", "side": "below" }
```

`side` is `above` or `below`. It is not exported. A Face that becomes one side of a Surface pair loses it
(`SplitAndPairStep#pair`, `PartitionAndPairStep#pair_regions` and `Adjacency.pair`). A native split, a copy and Make
independent carry it, which is safe: pieces are grouped inside one Zone and one parent Group, and only where they touch.

**Model setting**: dictionary `ph_composer.zones_grade` through `ModelSettings`:
`{ "kind": null | "height" | "surface", "height_m": null, "surface_paths": [] }`. Paths are persistent-id paths. A path
that no longer resolves, or is in another Building Version, is reported by `grade.get` as `missing`, and the run asks
for a new selection. A duplicated version has new ids, so its copy of a surface is selected again.

## Operations

| Name | Kind | Params | Answer |
| --- | --- | --- | --- |
| `ph_composer.zones.grade.get` | query | none | The setting and `missing` |
| `ph_composer.zones.grade.plan` | query | `grade`, optional `zones`, `exempt`, `include`, `limit`, `cursor` | `summary` and a page of `walls` |
| `ph_composer.zones.grade.split` | action, Undo name "Split Walls at Grade" | `grade`, optional `zones`, `exempt`, `include`, `expected_grade` | `summary` and `left`, first 50 with a total |
| `ph_composer.zones.grade.show`, `.hide` | view command | as `plan` | Draws or clears the lines |

- `grade` is `{ "height_m": n }` or `{ "surface": [path, ...] }`. `exempt` and `include` are Face references.
- A `walls` row: `reference`, `zone_name`, `result` (`cut`, `ground`, `outdoors`, `exempt`, `left`), `changes`,
  `reason`, `below_area_m2`, `above_area_m2`, `line_m`.
- `summary`: the counts in the PRD, `ground_wall_area_m2`, `unclassified`, and `floors_below` as references.
- The action saves the setting, the exemptions, the cuts and the boundaries in one proposal. Nothing to change adds no
  Undo step.

Codes, new in `zones/codes.rb`: `grade.component_below`, `grade.touches_zone`, `grade.surface_missing`,
`grade.surface_ambiguous`, `grade.wall_leans`, `grade.wall_hole`, `grade.line_assigned` are reasons on a row.
`grade.surface_invalid` (nothing selected, inside a Zone, or only upright Faces) and
`grade.surface_too_large` (over 50,000 triangles) refuse the call. Locked and shared walls use the existing `target.*`
codes as reasons. A surface path goes through `Scope#check_site_path!`.

## Geometry

Pure Ruby over detached values in metres, in `zones/grade/`.

1. **Surface** (`surface.rb`). Triangles from `Face#mesh` at their world transforms, indexed by their box in plan.
   Faces within 1° of upright are left out: they are the risers of steps. A height is a surface with no bounds.
2. **Heights along a wall** (`wall_line.rb`). A wall is upright within 0.1°. Use distance along the wall `s` and
   height `z`. Cut the wall's plan line at every triangle edge it crosses. Each length has a height at both ends from
   the triangle's plane. A jump over 1 mm between lengths is a step. A length with no triangle within 1 mm is
   `surface_missing`. Two heights over 1 mm apart along a length are `surface_ambiguous`.
3. **Simplify** the line to 10 mm, keeping both ends and every step. Neighbouring walls then meet at their corner.
4. **Pieces** (`pieces.rb`). Split the outline with the line, as `s` strips, and join strips that share an upright
   edge. This takes outlines that are not convex and lines with steps. A hole wholly on one side stays with that
   piece. A leaning wall and a height use the same code in the wall's own plane.
5. **Small pieces.** Drop the part of the line that bounds a piece under `Overlap::MINIMUM_AREA_M2` or
   `MINIMUM_WIDTH_M`, so it stays with its neighbour. Repeat until none is left.
6. **Glued components.** Take the corners of each glued instance's definition bounds at its world transform. If any is
   below the line, the wall is `component_below`.
7. **Touching Zones.** `Overlap.between` against other Zones' Faces whose boxes touch. Any result but `none` is
   `touches_zone`.
8. **Join** (GS-03, `rejoin.rb`). Faces with one `cut_id`, in one parent and plane, both sides Outdoors or Ground.
   Cancel shared edges, split where only part is shared, and chain the rest. One closed outline is the joined wall.
   Anything else is treated as separate walls.

## Writing

`GradeSplitStep` takes every wall in the plan. Preview fixes outlines, records and ids; the descriptor holds them all.

1. Resolve every Face and compare its record, geometry and glue with the preview. Any difference is `target.changed`.
2. GS-03 only: erase the shared edges of each joined wall, and find the Face left by its outline.
3. Draw the parts below with `FaceSplit.apply_many`, with glued components allowed. Match each piece by outline
   within `POINT_TOLERANCE_M`, then check that the areas add up. Share the matching code with `PartitionAndPairStep`.
4. Write each record and stamp. Below is Ground, above is Outdoors, with one new `cut_id` per wall.
5. Set `glued_to` for each glued component to the piece that contains it, and check its matrix has not moved.
6. `check_identity_removal!` for a Face id that no piece keeps, as Solve does.

Ids on a first cut follow GS-D5, with extension copy rules checked in the preview as `Zones.side_plan` does. On a
joined wall each new piece takes the record of the old piece on its side that it overlaps most; any further piece is a
copy with a new id. Amend "Splits and copies" in the contract with this case.

Only Zones whose walls change are in the declared scope. This is a named batch over Zones, as Suggest classification
is, so the 250-Face gesture limit does not apply.

## Stages

Each is one PR through `pr-loop`. Every stage bumps the API minor version in `shell/api.rb`, updates `context/` and
runs `make fixtures`.

### GS-01: heights, lines and the plan

State: built 2026-12-17, [PR #845](https://github.com/ph-composer/ph-composer-skp/pull/845). Host row GS00 owed. The offline timing was 0.24 s for a height
and 0.57 s for a 5,000-triangle terrain over 200 Zones, so no prefilter (GS-D25).

- New: `features/zones/grade/{surface,wall_line,pieces,plan,settings,schema}.rb`,
  `features/zones/declarations/grade.rb` with `get` and `plan`. The `grade` Face value and the setting.
- Tests, pure: a height; one sloped Face; a terrain of many triangles; a step; a pit at part of a wall; a surface with
  a hole exactly at the walls; one that stops short; two heights; an L-shaped outline; a gable; a curved wall of 12
  Faces whose ends meet; a hole above, below and crossed; slivers at the top, bottom and a corner; line simplified.
- Tests, query: each `result` and `reason`; checked Zones only; Surface, Adiabatic and AttachedZone walls untouched;
  the active version only; a surface at the root, in the active version and in another one; a Zone in a rotated and
  mirrored Group; paging.
- Time `plan` on the 200-Zone fixture with a 5,000-triangle surface. Over 1 s, compute lines only for walls whose box
  meets the surface's heights.

### GS-02: the split

State: built 2026-12-17, [PR #848](https://github.com/ph-composer/ph-composer-skp/pull/848). Host rows GS01 to GS04 owed, recipe in the sweep packet's host recipes. The
handler is `grade/split.rb` and the step `grade/split_step.rb`; changes GS-D28 to GS-D37. Offline, one split of
800 walls over 200 Zones took 3.6 s in the stub; the host time is row GS04.

- New: `features/zones/grade/split_step.rb`, the action, and a `grade_walkthrough.rb` in `tools/examples/authoring/` that
  prints what SketchUp made, as `cut_walkthrough.rb` does.
- Edit: `FaceSplit` (allow glued components, outline direction), the three pairing writers that drop `grade`.
- Until GS-03, pieces of an earlier cut are cut as they stand.
- Tests: one Undo step; ids unique with no repair; survivor and fresh ids; `user_data` and extension data on both
  pieces; an extension with no copy rule leaves the wall whole; Windows glued to the piece above; exempt and include;
  a locked Zone skipped; a Locked version refused; Solve after a split, and a split after Solve; a stale preview
  refused; a failed cut rolls everything back; an Edge with a Thermal Bridge reads the same total length; a run with
  nothing to change.
- Docs: `context/CONTRACTS.md` ("Zones geometry rules", a "Grade" part), `UBIQUITOUS_LANGUAGE.md` (Grade, Grade
  surface), `AGENT_INTERFACE.md`, `docs/AGENT_GUIDE.md`, and the new host facts in `SKETCHUP_HOST_BEHAVIOR.md`.

### GS-03: run again

State: built 2026-12-17, [PR #850](https://github.com/ph-composer/ph-composer-skp/pull/850). Host row GS05 owed, recipe in the sweep packet's host rows owed. The pure join is
`grade/rejoin.rb`, the Model side `grade/joined_walls.rb`, the erase `FaceSplit.join`; changes GS-D38 to GS-D45.

- New: `features/zones/grade/rejoin.rb`; join in the step.
- Tests: the grade up, down and off the wall; different Assemblies above and below kept on their sides; three pieces
  becoming two; a piece since set to Adiabatic is not joined; a record on the old line gives `line_assigned`, read as
  any `ph_composer.*` dictionary on the edge so Zones names no other feature; a Face id another record names is not
  removed; exempting a wall that was cut.

### GS-04: the dialog

State: built 2026-12-17, [PR #852](https://github.com/ph-composer/ph-composer-skp/pull/852). Host rows GS06 and GS07 owed, recipe in the sweep packet's host rows owed; changes
GS-D46 to GS-D53. Browser check `tools/ui-preview/grade_split_checks.cjs`.

- New: `html/features/zones/grade_split.js`; the icon button in the Zones page header (`overview.js`); add the file to
  `html/index.html`.
- Edit: `LocateHighlight` takes segments with a dash style, and `grade.show` uses it. Closing the dialog, Escape and a
  Model change clear it.
- Ask for the plan on open and 300 ms after each change; drop an answer that arrives after a later request.
- JS tests: both grade kinds, unit conversion, a missing surface, each summary line, left whole and left out, nothing
  to change, a refused split, dispose while pending.
- UI preview checks in light and dark, imperial and SI. `docs/PRODUCT.md` gets "Split walls at grade".
- Follow-up from GS-01's review: `floors_below` tests a Floor's corners only, so a pit or a gap in the surface under
  the middle of a Floor is not seen. Sample the inside too before the dialog offers **Locate** on that list.

## SketchUp rows

Proposed ids; the stage adds them to `planning/native-acceptance/cases.json`. All need SketchUp.

| Id | Stage | Check | Needs |
| --- | --- | --- | --- |
| GS00 | GS-01 | Bridge (`tools/hostkit/grade_plan_check.rb`): a holed terrain Face round the small building-versions building; cut walls match the plane. The 200-Zone file with a 5,000-triangle terrain; each plan under 1 s. In `cases.json` | SketchUp, bridge only |
| GS01 | GS-02 | Bridge: a box on a sloped Face, and an L-shaped wall on a stepped one. Pieces, areas, ids; Undo, Redo, save and reopen. Passed 2026-12-16 but for the Edit menu's Undo label | SketchUp, bridge only |
| GS02 | GS-02 | Bridge: a wall with two Windows above the line. Both are glued to the piece above, open it, and have not moved. Passed 2026-12-16 | SketchUp, bridge only |
| GS03 | GS-02 | Bridge: an Edge with a Thermal Bridge crossing the line; total length unchanged. Passed 2026-12-16 | SketchUp, bridge only |
| GS04 | GS-02 | Bridge: the 200-Zone fixture; time the split. Over 10 s, report it before merging | SketchUp, bridge only |
| GS05 | GS-03 | Bridge: raise, lower and remove the grade. One Face where the wall is whole again, records on their sides, Windows still glued | SketchUp, bridge only |
| GS06 | GS-04 | Select a terrain, see the lines, split, **Select Ground walls**, one Undo | SketchUp, panel |
| GS07 | GS-04 | Leave out a wall, split, change the height, split again; the wall stays Outdoors | SketchUp, panel |

## Done when

#792's four wants hold, GS01 to GS07 pass or are listed as owed, and `context/CONTRACTS.md` holds the contract.

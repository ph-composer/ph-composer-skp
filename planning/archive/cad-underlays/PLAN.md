# CAD underlays: build plan

DATE: 2026-12-16
STATUS: Implemented. The CU02 investigation closed with [#912](https://github.com/ph-composer/ph-composer-skp/issues/912). Excluding CAD by tag follows in [#949](https://github.com/ph-composer/ph-composer-skp/issues/949). See [stage results](README.md#stages).
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#798](https://github.com/ph-composer/ph-composer-skp/issues/798)

## What was checked

SketchUp's [Ruby API](https://ruby.sketchup.com/Sketchup/Model.html#import-instance_method), its
[importer options](https://ruby.sketchup.com/file.importer_options.html) and its
[CAD help page](https://help.sketchup.com/en/sketchup/importing-and-exporting-cad-files), read on 2026-12-16; the
[measured host behaviour](../../../context/SKETCHUP_HOST_BEHAVIOR.md); and the code. The table records the original assumptions. See [CU-S1 results](README.md#importer-measurement).

| Fact | Source | Status here |
| --- | --- | --- |
| `Model#import(path, options)` picks an importer by file extension and returns true or false | API | Documented |
| `DefinitionList#import(path, options)` returns the definition and places nothing (2021.1). Its example is a DWG. It raises `IOError` with no file and `ArgumentError` with no importer | API | Documented; unmeasured |
| DXF and DWG take `preserve_origin`, `merge_coplanar_faces`, `orient_faces`, `import_materials`, and `show_summary` as every importer does | API | Documented. No units option is listed |
| The import dialog also has units, layers as groups, flatten, text, dimensions and hatches | Help page | Ruby has no listed option for them |
| Neither page says anything that differs on macOS | API, help page | Unmeasured |
| On SketchUp 26.1.188 and macOS, `Model#import` of a DXF with `show_summary` and the rest false and `preserve_origin` true opened no dialog, added one component and ended the open operation | Seen while building the model in #798 | Not yet a recorded measurement; CU-S1 repeats it |
| DWG on macOS; text, hatches and layers as imported; time with 100,000 edges | None | Unmeasured |
| SketchUp snaps to a shown, locked Group as to any other; native Move, Copy and double-click leave it alone | Host behaviour | Measured |
| Ruby can transform, explode, erase and write attributes on a locked Group | Same | Measured |
| `erase_entities` skips a locked Group without saying so | Same | Measured. Use `erase!` |
| An action cannot ask for a file; a setup command can | `shell/registry.rb` | Choosing the file and importing it are two operations |
| A claiming record ends the Building Versions walk by default, and such a Group outside every version is listed for adoption | `core/records/entity_store.rb`, `collect_outside_group` in `core/building_versions.rb` | Turn that off for this store (CU-D10) |
| The export snapshot captures every Edge in the Model | `export/geometry_snapshot.rb` | It needs the skip too |

## Records

**Underlay**: dictionary `ph_composer.underlay` on the Group, prefix `und_`, schema 1.

```json
{ "schema_version": 1, "id": "und_Ab12Cd34Ef56", "kind": "plan",
  "file_name": "first-floor.dxf", "source_sha256": "…",
  "fit": { "drawing_m": [[0, 0], [9.144, 0]], "model_m": [[0, 0, 3.2], [9.144, 0, 3.2]],
           "scale": 1.0 },
  "tag_persistent_id": 4821 }
```

- `kind` is `plan` or `upright`. `fit` is null until the drawing is placed. `drawing_m` is in the Group's own coordinates.
- The fit is the Group's transformation. The name is the Group's own name.
- `file_name` and `source_sha256` are null for a Group the user marked.

**Grid**: dictionary `ph_composer.underlay_grid` through `ModelSettings`:
`{ "lines": [{ "label": "A", "points_m": [[0, 0], [0, 12.2]] }], "heights": [{ "label": "First floor", "height_m": 3.2 }] }`.

Neither is exported. The HBJSON and its report do not name underlays.

## The skip

`EntityStore` gets an option, `skips_walks: true`, and a reader, `skips_walk?(entity)`, true when the entity carries such a
record, readable or not. The underlay store is built with `claims_entity: true, stops_version_walk: false,
skips_walks: true`. No walk names the feature.

**With #789.** That stage gave the walks one test for "nothing of ours in here", kept by definition:
`Records::RecordFree#skip?`, asked through `Scope#record_free?`. CU-01 puts `skips_walk?` at the head of it, so a marked
Group is passed over without being read even once, and points at it the walks #789 left alone: the export snapshot,
the container watch, shading's preflight, the claim and removal checks, and the identity counts in Solve and split repair.

The walks found on 2026-12-16. The list is where to start; the raising Group below is what proves it complete:

- `core/building_versions.rb`: the index walk, `collect_outside`, `count_outside_zones`, `adoptable_subtree_flags`.
- `core/scope.rb`: `skip_outside_version?` and `enter_site_container?`.
- `export/geometry_snapshot.rb`, `session/container_watch.rb` (its observers too), `line_groups/scan.rb` (both walks).
- Zones: `options/inventory.rb`, `zone/occurrences.rb` (Zones and Faces), `zone/split_identity_repair.rb`, `zone/repair.rb`,
  `faces/reference_targets.rb`.
- Descents that use a queue: `claimed_within?` and `records_within` in `core/records/entity_store.rb`, and `cutting_within?` in
  `shading/preflight.rb`.
- `spaces/scan/occurrences.rb` (both), `windows/units/occurrences.rb`, `thermal_bridges/scan/occurrences.rb`,
  `piping/scan/occurrences.rb`, `shading/inventory.rb`, which its preflight shares.

Reads that list the Model for an agent show the Group and its mark, and do not go inside.

**The test that holds it:** a stub Group with the mark whose contents raise when read. Run every registered query with no
required params, every preflight, every Colour-by mode, Make Zone and a full export with it in the Model. A new walk that
forgets the skip then fails.

## Operations

| Name | Kind | Params | Does |
| --- | --- | --- | --- |
| `ph_composer.underlays.files.choose` | setup command, `approval` kind `open_file` | none | Checks the extension, reads name, size and SHA-256, and keeps the path in the session under a `file_id` |
| `ph_composer.underlays.import` | action, "Import Underlay" | `file_id`, optional `name` | Adds the Group, flat at the origin, locked, tagged and marked |
| `ph_composer.underlays.mark` | action, "Mark as Underlay" | `entity_path` | Locks, tags and marks a root Group that holds only edges at any depth |
| `ph_composer.underlays.fit` | query | `kind`, `drawing_m`, `model_m` | Scale, what it means, the turn, how far point 2 lands off |
| `ph_composer.underlays.place` | action, "Place Underlay" | `id`, the same three | Writes the fit and the transformation |
| `ph_composer.underlays.rename`, `.remove` | action | `id`, `name` | Group and tag together |
| `ph_composer.underlays.list` | query | none | Each record, its name, height or plane, shown or hidden |
| `ph_composer.underlays.edges.list` | query | `id`, optional `box_m`, `limit`, `cursor` | The drawing's edges in its own coordinates |
| `ph_composer.underlays.grid.get`, `.update` | query, action | the grid | |
| `ph_composer.underlays.grid.check` | query | optional `ids` | Per underlay and line: result, offset, the run found |
| `ph_composer.underlays.point_tool.start`, `.stop` | view command | `purpose` | The picking tool |

Codes: `underlay.file_unsupported`, `underlay.file_changed`, `underlay.import_failed`, `underlay.empty`,
`underlay.points_coincide` (under 10 mm apart in the drawing or the Model), `underlay.points_not_level`,
`underlay.holds_other` (a Group with Faces or PH-Composer records), `underlay.group_open` (a Group is open for editing:
"Close the open Group first").

## Geometry

Pure Ruby, in metres, in `features/underlays/fit.rb` and `grid_check.rb`. `p1`, `p2` are drawing points, `q1`, `q2` Model points.

1. **Plan.** Scale is `|q2 − q1| / |p2 − p1|` in plan, then settled by the PRD's table. The turn about Z is the direction of
   `q2 − q1` less the direction of `p2 − p1`; "As drawn" is 0. Move so `p1` lands on `q1`.
2. **Upright.** Swap the pairs when `p2` is left of `p1`. Drawing X runs along `u`, the unit vector from `q1` to `q2` in plan;
   drawing Y runs up. The scale uses the horizontal distance in the drawing. The normal is `u × Z`, towards the reader: with
   `u` east it is south. Amber at a rise over 0.5% of the run; refused over 5%.
3. Every fit is a turn, one scale and a move. Its determinant is positive, so nothing is mirrored. Assert it.
4. **Grid check.** Put each edge through the fit. Keep those within 0.5° of the line and with both ends within 300 mm. Group
   by offset to 1 mm, add up the lengths, and take the group with the most. For an upright drawing a grid line becomes the
   upright line where it meets the plane; one within 5° of the plane is left out.

## Stages

Each is one PR through `pr-loop`. Every product stage bumps the API minor version in `shell/api.rb`, updates `context/` and
runs `make fixtures`. Test drawings are synthetic and made for the test.

### CU-S1: measure the importer

On SketchUp 2026 and macOS, through the host bridge, on a new Model. Use one small drawing with lines, a polyline, an arc, a
block, text, a solid hatch, three layers and a known 30 ft line, as DXF in inches, feet, millimetres and with no units, and
as DWG. Use one DXF with 100,000 lines.

| Question | Decides |
| --- | --- |
| Does `DefinitionList#import` read DXF and DWG, with no dialog? | Route A or C |
| Inside `start_operation`, does either call end the operation? How many Undo entries, and what does each undo? | Route A, or B |
| What does a bad file do: raise, return false, or open a dialog? | `underlay.import_failed` |
| What length does the 30 ft line have for each file unit? | The unit slips in the PRD |
| What arrives for text, hatch, block, arc and layers? | What to remove |
| Seconds for 100,000 lines, then for removing Faces, text and layers | Whether to warn by file size |
| Does a tag folder take a new tag, and does one Undo remove both? | CU-02 |
| With the Building Group open, does the Line tool snap to a locked Group outside it? | The user guide |

Routes, best first. **A**: `DefinitionList#import` inside the action's operation; one Undo step. **B**: the same call before the
operation, then one operation that adds the Group; Undo leaves an unused definition until Purge Unused. **C**:
`Model#import`, then an operation that takes its component into the Group; Undo twice, and the message says so.
CU-02 takes the first that works.

Record the answers in `context/SKETCHUP_HOST_BEHAVIOR.md` and this packet. The result is one docs commit.

### CU-01: the mark, the skip and the sums

- New: `features/underlays/{install,codes,schema,fit,grid_check}.rb`; `skips_walks` in the entity store.
- Tests: the raising Group above; a damaged mark still skips; a Model with versions does not list it as left outside, and
  Duplicate does not copy it; Make Zone, Set as Shading and `adopt_outside` leave it alone.
- Tests, fit: a turned plan; each unit slip and its inverse; 0.09% and 0.11% off; a scale of 1.013; both orders of points on an
  upright drawing; not level; the same point twice; the determinant over random fits.
- Tests, grid: agrees; off by 24 mm; a longer grid line beside a nearer wall; nothing near; a grid line along the plane.
- Docs: `context/CONTRACTS.md` ("Underlays", and the skip under "Geometry records"), `context/EXTENSIBILITY.md` (the option),
  `UBIQUITOUS_LANGUAGE.md` (Underlay, Grid line, Height line).

### CU-02: import and place

- New: `features/underlays/{files,import_step,place_step,mark_step,remove_step,reads}.rb` and its declarations.
- The import step writes the mark before it fills the Group, so the container watch never reads the drawing. Then: one
  instance of the definition, not exploded; erase Faces and text at every depth; clear every tag; remove the tags this import
  made and no others; lock.
- Compare the file's SHA-256 with the one read at choosing, and refuse `underlay.file_changed`.
- Extend the SketchUp stub with what CU-S1 measured.
- Tests: each code; one Undo step for place, rename and remove; a tag the user already had is kept; place again from the stored
  points; no path in the Model, a result or the log; agent access needs the setup grant and an approved location.
- Docs: `AGENT_INTERFACE.md`, `docs/AGENT_GUIDE.md`.

### CU-03: the dialog and the tool

- New: `html/features/underlays/dialog.js`, `features/underlays/point_tool.rb`. Follow "Viewport tools" in
  `context/EXTENSIBILITY.md`. The tool takes a drawing point only from the underlay being placed.
- Edit `html/features/zones/overview.js`: the page header takes icon actions other features register. Document it there too.
- A drawing whose place step was abandoned stays listed as "Not placed".
- JS tests: each place step; typed and matched; each scale message; feet and inches, and SI; Cancel removes; Escape leaves the
  tool, then the step, then the dialog; a Model change; dispose while pending.
- UI preview checks in light and dark. `docs/PRODUCT.md` gets "Bring in CAD drawings".

### CU-04: the grid

- New: the Grid section of the dialog, the check's result in each row and **Locate** through the shared highlight.
- Tests: a line typed and picked; labels unique; each result; out of date after a placement or a grid change.
- Time the check on 100,000 edges in one drawing. Over 2 s, read the edges in slices as the export snapshot does.

## SketchUp rows

On 2026-12-19 Ed separated CU02 from the merge decision for #798. The original
criterion below remains the baseline for [#912](https://github.com/ph-composer/ph-composer-skp/issues/912).

Proposed ids; the stage adds them to `planning/native-acceptance/cases.json`. All need SketchUp.

| Id | Stage | Check | Needs |
| --- | --- | --- | --- |
| CU01 | CU-02 | Bridge: import a DXF and a DWG, place a plan and two facing elevations; known points within 1 mm; Undo, Redo, save and reopen | SketchUp, bridge only |
| CU02 | CU-02 | Bridge: with a 100,000-line underlay, a commit, Make Zone and an HBJSON export take the same time as without, within 10%, and the HBJSON is the same | SketchUp, bridge only |
| CU03 | CU-03 | Choose a file in the native picker, pick two points, type the rest, place | SketchUp, panel |
| CU04 | CU-03 | Match an elevation to the plan; it reads the right way round from outside | SketchUp, panel |
| CU05 | CU-03 | Draw a Zone's floor snapping to a locked plan, with the Building Group open and closed | SketchUp, panel |
| CU06 | CU-04 | Pick two grid lines, check; move a drawing 24 mm with Place again, check; Locate | SketchUp, panel |

## Done when

#798's three wants hold, CU01 to CU06 pass or are listed as owed, the importer's behaviour is in
`SKETCHUP_HOST_BEHAVIOR.md`, and `context/CONTRACTS.md` holds the contract.

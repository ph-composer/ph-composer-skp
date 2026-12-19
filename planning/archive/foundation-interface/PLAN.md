# Foundation interface: build plan

DATE: 2026-12-19
STATUS: Complete and archived (FI-U1 released, FI-01 to FI-03 merged, PHX 1.61.29 vendored, FI01 to FI05 passed 2026-12-19)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#782](https://github.com/ph-composer/ph-composer-skp/issues/782)

## What was checked

Run on 2026-12-16 on PHX 1.61.9 with honeybee-ph 1.33.77 (this repository's pins). A synthetic box model went
through HBJSON, was read back, and was written by PHX.

| Case | Result |
| --- | --- |
| All three types on one Room | METr `lFoundPH` holds types 1, 3 and 4; the WUFI XML holds three foundation interfaces. Repeated on the current PHX and honeybee-ph sources |
| Two Rooms in one Segment, interfaces on one Room, then on both with the same identifier | The same list both times: PHX merges by identifier |
| Two Segments, interface on one | Only that Segment's zone has it |
| One Wall to an attached zone | The attached zone has a second copy, with its own id in `idZrel` (FI-U1) |

The values need no change in honeybee-ph or PHX.

## Records

Extension `ph_composer.foundation_interface.segment` on `ph_composer.zones.building_segment`, schema 1, export
relevance `required`:

```json
{ "interfaces": [
  { "type": "heated_basement",
    "values": { "floor_area_m2": null, "floor_u_w_m2k": null, "exposed_perimeter_m": 41.5,
                "depth_below_grade_m": null, "wall_u_w_m2k": null } } ] }
```

- `type` is `heated_basement`, `slab_on_grade` or `suspended_floor`. Zero to three entries.
- `values` has exactly its type's keys. Null follows the Model or the default.
- `slab_on_grade` keys: `floor_area_m2`, `floor_u_w_m2k`, `exposed_perimeter_m`.
- `suspended_floor` adds `crawlspace_wall_height_m`, `crawlspace_wall_u_w_m2k`, `crawlspace_floor_u_w_m2k`
  and `vent_opening_m2`.
- Areas, perimeter and U-values are above 0. Depth, height and openings are 0 or more.
- No payload reads as `{ "interfaces": [] }`.

The feature requires `ph_composer.zones` and `ph_composer.assemblies`. It owns the extension, its validator, both
queries, the preflight and the export section. Follow `features/certification/` for the shape and
`features/mechanical/segment/heat_pump.rb` for a null that means automatic.

## Export path

Ruby section `ph_composer.foundation_interface.export.interfaces` requires the Zones, Faces and constructions sections and
claims the extension through `entity_projections`. One record per complete interface:

`{ id, zone_id, type, name, values }`. `id` is `<Segment export identifier>_foundation_<n>`. `zone_id` is the
exported Zone with the lowest id in the Segment. `name` is the type's panel label, numbered when one type
repeats.

Python `FoundationSection` (`foundation_sections.py`) has `attaches = Attachment(ROOM, zone_id)` and calls
`room.properties.ph.add_foundation`.

| Value | honeybee-ph attribute | METr key | WUFI XML |
| --- | --- | --- | --- |
| Heated basement: floor area | `floor_slab_area_m2` | `flSArea` | `FloorSlabArea` |
| floor U-value | `floor_slab_u_value` | `bmentFlU`, `slabFlU` | `U_ValueBasementSlab` |
| perimeter | `floor_slab_exposed_perimeter_m` | `flPer` | `FloorSlabPerimeter` |
| depth | `slab_depth_below_grade_m` | `bmentDepth` | `DepthBasementBelowGroundSurface` |
| wall U-value | `basement_wall_u_value` | `bmentWU` | `U_ValueBasementWall` |
| Slab on grade: area, U-value, perimeter | same three names | same | same |
| perimeter insulation position, always undefined | `perim_insulation_position` = 1 | `posPerIns` | `PositionPerimeterInsulation` |
| Suspended floor: floor area | `crawlspace_floor_slab_area_m2` | `ceilCelA`, `flSArea` | `FloorCeilingArea` |
| floor U-value | `ceiling_above_crawlspace_u_value` | `ceToUCU` | `U_ValueCeilingToUnheatedCellar` |
| perimeter | `crawlspace_floor_exposed_perimeter_m` | `flPer` | `FloorSlabPerimeter` |
| wall height above grade | `crawlspace_wall_height_above_grade_m` | `hcsWAG` | `HeightBasementWallAboveGrade` |
| wall U-value | `crawlspace_wall_u_value` | `wallUcsAG` | `U_ValueWallAboveGround` |
| crawlspace floor U-value | `crawlspace_floor_u_value` | `crawlFlU` | `U_ValueCrawlspaceFloor` |
| vent openings | `crawlspace_vent_opening_are_m2` (sic) | `crowlSVentO` | `CrawlspaceVentOpenings` |

PHX sets the METr setting `flSlabTs` to user defined, as Phius requires (1.4.4.4). PH-Composer has no WUFI-Passive
exporter yet (#764); the WUFI column is what PHX writes from the same HBJSON.

## Working the values out

`FoundationInterface::Suggestion` is pure Ruby over detached Face values: Zone id, Segment id, Face type, boundary
condition, world loops in metres, and the Assembly's construction resistance and thickness. The query and the
export both call it, so the dialog and the file cannot disagree. Both build their input from a captured
`GeometrySnapshot`, as `Windows::ExportProjection.preflight` does. Left-out Zones are not read.

1. **Floors.** Ground `Floor` Faces. Two join when they share a length of edge at the same height, within 1 mm.
   Share the joined groups out by the rule in the PRD.
2. **Edges.** Every loop edge of those floors, directed so the floor is on the left seen from above. Compare in
   plan with a 1 mm tolerance, splitting edges where they only partly overlap. Drop any length that another
   exported Ground floor runs along in the opposite direction. This removes joints between floors, party
   lines and the edges of a pit.
3. **Walls.** For each length left, find the Zone's Wall with an edge on it. Surface, Adiabatic or an air
   boundary drops it. Outdoors, Ground or AttachedZone keeps it. No Wall, or an unclassified one, gives no
   perimeter and the reason names the Zone.
4. **Depth.** Ground Wall area in the Segment, divided by the perimeter from step 3. No Ground Wall gives no
   depth.
5. **Inside the walls**, heated basement only. Edge *e* has length `L` and its Wall's Assembly thickness `t`.
   Where exactly two kept edges *a* and *b* meet with turn angle `φ` (positive at an outside corner), edge *a*
   is shortened by `(t_b − t_a·cos φ) / sin φ`, and by 0 when they are in line. At an end with no kept
   neighbour it is not shortened. Then `L_in = L − shortenings`, the perimeter is `Σ L_in`, and the area is
   `A − Σ t·(L + L_in)/2`. Check: 10 m by 8 m with 0.3 m walls gives 69.56 m² and 33.6 m. A wall with no
   Assembly gives no area or perimeter.
6. **U-values.** `1 / (R_construction + Rsi)`, with Rsi 0.17 for a floor, 0.13 for a wall and no outside film,
   weighted by area. Do not use the Assembly's displayed U-value: its films follow its own exterior
   condition, which may not be Ground. An Assembly with no resistance gives no U-value.

## Stages

Each is one PR through `pr-loop`. Every Composer stage bumps the API minor version in `shell/api.rb`, updates
`context/` and runs `make fixtures`.

### FI-U1: PHX, foundations on the heated zone only

- `PHX/to_METr_JSON/metr_schemas.py`: `_PhxZone` writes `lFoundPH` only when the zone is not an attached zone.
- Test: a Segment with one attached zone and two foundations; the heated zone has two and the attached zone none.
- Update the METr reference files that change. Merging releases PHX; move the pin here with the next Composer
  stage.

### FI-01: feature, record, export and checks

- New: `features/foundation_interface/{install,codes,segment,export,preflight}.rb`,
  `python/ph_composer_translation/foundation_sections.py`, `contract/foundation_records.py`.
- Edit: `extension.rb` (after Certification), `composition.py`, the panel's `workedOn` for `ph_composer.foundation_interface`,
  the runtime manifest.
- A null with no default is `foundation_interface.value_missing` until FI-02.
- Ruby tests: the validator (types, exact keys, four entries refused, signs), `get` with and without a payload,
  each finding, left-out Zones ignored, a save through `save_segment_settings` with one Undo step.
- Python tests: each type's attributes, undefined insulation position, two Rooms in one Segment giving one copy,
  conformance after reload, and the METr keys in the table above through PHX.
- Docs: `context/CONTRACTS.md` (a "Foundation interfaces" section), `AGENT_INTERFACE.md`,
  `UBIQUITOUS_LANGUAGE.md` (Foundation interface, Exposed perimeter), `docs/AGENT_GUIDE.md`.

As built (2026-12-16): the export record also carries `building_segment` and `sources`, for the report. The section
requires the Zones and Faces sections; FI-02 adds the constructions. The preflight reads Ground Faces from a
snapshot through `Zones::Faces::ExportProjection.segment_envelope`, since Zones' Face storage is private to it. The
panel's `workedOn` call is `html/features/foundation_interface/section.js`; FI-03 adds `segment_section.js` beside it.
PHX stays at 1.61.22, which already holds FI-U1.

### FI-02: values from the Model

- New: `features/foundation_interface/{suggestion,plan_edges,live}.rb` and the `segment.suggest` query.
- Edit: `features/assemblies/export.rb` registers a `projection:` of `{ assembly_id, r_construction_m2k_w,
  thickness_m }`, so a feature that requires Assemblies reads it through `reader.section`.
- Tests, pure Ruby: rectangle; L-shape; two Zones with a party wall; a pit; a walk-out with one Outdoors side;
  a two-level basement; two wall thicknesses; a To neighbour side; an Attached zone side; a wall split in two
  above one floor edge; a basement beside a slab on grade; a basement whose
  inner Zone has no outside wall, beside a slab on grade; two slabs on grade (nothing found); a wall with no
  Assembly; an Assembly whose exterior condition is Outdoors on a Ground Face.
- One test that the query and the export give the same numbers for one Model.
- Time `segment.suggest` on the 200-Zone fixture and record it in the PR. Over 1 s on the host, read only the
  Segment's Zones and their neighbours.

As built (2026-12-16, [PR #835](https://github.com/ph-composer/ph-composer-skp/pull/835)): as above, with the changes FI-C1 to FI-C3 in DECISIONS.md. The query answers
`{id, interfaces, unreadable}`, one entry per type with `values`, `reasons`, `zone_ids`, `floor_count` and
`wall_thicknesses_m`; values are rounded to 4 places. The export section now requires the constructions section.
Timing, offline only (Ruby 3.2.2, Apple M1 Max), on a synthetic copy of the 200-Zone layout with every floor Ground
in one Segment (1,200 Faces): `segment.suggest` 126 to 149 ms, `Suggestion.call` alone 63 ms. The host number is
row FI01. The host's export walk of the 200-Zone file alone measured 1.7 to 1.9 s
([building-versions MEASUREMENT.md](../../features/unscheduled/building-versions/MEASUREMENT.md)), so the call may pass 1 s there; reading
only the Segment's Zones and their neighbours needs a partial snapshot capture, which is new core API, and waits for
that number.

FI-02b (2026-12-17): the host took 1,017 to 1,076 ms median for `segment.suggest` on a 27-Zone multifamily model, so
the query and the checks now read a partial snapshot of the Zones alone (DECISIONS.md, FI-C4). Offline, with four
cutting Windows a Zone, a 20,000-Edge CAD underlay and a 500-Face shading Group: 27 Zones 306 to 37 ms, 200 Zones 467
to 210 ms; the bare 200-Zone boxes above 209 to 187 ms, of which `Suggestion.call` is about 100 ms, all one Heated
basement with Ground Walls. Row FI01 re-times it on the host.

### FI-03: the panel section

- New: `html/features/foundation_interface/segment_section.js`; add it to `html/index.html`.
- Edit: `html/features/zones/segment_settings.js`. A section may declare `receive(state, draft, context)`, called
  on each snapshot while the dialog is open. Without it a section cannot hear the answer to a read it sent.
  Document it in `context/EXTENSIBILITY.md`, "Building Segment settings".
- Move `row` and `number` from `html/features/mechanical/segment_settings.js` into that Zones module, and point
  Mechanical's two sections at it. This feature does not require Mechanical.
- The read uses `request.channel(session, send, label, "query.invoke")`, as
  `html/features/thermal_bridges/shared.js` does. Ask on open and when the list of types changes.
- JS tests: the five screen states, blank and typed values, unit conversion, type change, the limit of three, an
  answer that arrives after a later request, dispose while pending, and an unreadable payload kept as stored.
- UI preview checks in light and dark, imperial and SI. `docs/PRODUCT.md` gets "Set the foundation".

As built (2026-12-17): as above, with the changes FI-C5 to FI-C8 in DECISIONS.md. `row` and `number` are
`SegmentSettings.row` and `SegmentSettings.number`, and their classes moved from `mech-segment-*` in mechanical.css
to `phc-segment-settings-value` and `phc-segment-settings-unit` in zones.css, which the Design System bundles. A blank
field's placeholder is the Model's number, the default, "Working out" or "Enter"; an entered one shows at the unit's
edit rounding. The section asks again, after resetting its channel, on open, on Add, Remove and a change of type.
Tests: `tests/foundation_interface_section_test.js` (eleven cases through Zones' dialog), the parity check against
`foundation_choices.json`, and `tools/ui-preview/foundation_interface_checks.cjs` with captures in SI and IP, light
and dark, at the three panel sizes; the preview host answers `segment.suggest` with synthetic numbers.

## SketchUp rows

Proposed ids; the stage adds them to `planning/native-acceptance/cases.json`. All need SketchUp.

| Id | Stage | Check | Needs | Result (2026-12-19) |
| --- | --- | --- | --- | --- |
| FI01 | FI-02 | Bridge: `segment.suggest` on a two-Zone basement box matches the hand calculation | SketchUp, bridge only | Pass (`e80e4accd0c1`; bare 200-Zone medians 193.51 / 97.14 / 97.56 ms) |
| FI02 | FI-03 | Add Heated basement, type a depth, Save, reopen, one Undo, Redo | SketchUp, panel | Pass (`e80e4accd0c1`) |
| FI03 | FI-03 | Change a Wall from Ground to Outdoors; the blank depth follows and the typed one stays | SketchUp, panel | Pass (`e80e4accd0c1`) |
| FI04 | FI-03 | `foundation_interface.missing` on the Export tab, gone after adding one | SketchUp, panel | Pass (`e80e4accd0c1`) |
| FI05 | FI-03 | Import the METr file with an attached zone: types, values and one set of interfaces; it calculates | SketchUp, METr | Pass on PHX 1.61.29 (`37e953da3121` / `d94fce2a8a68`); Run 1 failed on PHX 1.61.28 |

See [evidence](../../native-acceptance/evidence/foundation-interface-2026-12-19.md).

## Done when

#782's four wants hold, FI01 to FI05 pass, and `context/CONTRACTS.md` holds the contract (updated for PHX 1.61.29).

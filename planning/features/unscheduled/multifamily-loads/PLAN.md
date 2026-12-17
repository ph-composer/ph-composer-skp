# Multifamily lighting and plug loads: build plan

DATE: 2026-12-16
STATUS: In progress. MF-01 and MF-02 built (see README); MF-03 not started
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#785](https://github.com/ph-composer/ph-composer-skp/issues/785)

## What was checked

Run on 2026-12-16 on PHX 1.61.9 with honeybee-ph 1.33.77 (this repository's pins), and again on the current sources
of both with the same result. Two synthetic Rooms per residential Segment, written to HBJSON, read back, and sent
through PHX. The loads are invented.

| Case | METr `lHomeDev` |
| --- | --- |
| Today's devices on 4 units | Types 13, 14, 15 and 16, the single-family rows |
| Five user-defined loads on one Room | Three rows of type 17 and two of type 18, quantity 1, each with its own kWh in `enDrU1` and its own `inCondSp`. WUFI has the same five |
| Two Segments with five each | Five in each case |
| The same five on both Rooms | Every load doubled: PHX adds up quantities by identifier |
| Five, with the single-family devices left in | Both sets export, so the loads count twice |
| One load at 0 W, and a plain Process of 500 W on each Room | One row. PHX reads plain ones for a non-residential Segment only, and the 0 W Process survives the HBJSON |

The N-7 formulas, written from the Guidebook, reproduce every result they cover in the workbook's own saved sample to
within 1e-6 kWh, with 365 days: dwelling plug loads, interior and exterior lighting, garage, common-area lighting and
occupancy. The sample uses the unit method. The elevator table was read in the ENERGY STAR guideline itself.

## Records

Segment extension `ph_composer.programs.multifamily_loads`, schema 1, export relevance `required`:

```json
{ "method": null,
  "interior_high_efficacy": null, "exterior_high_efficacy": 1.0,
  "garage_lighting": false, "garage_high_efficacy": 1.0,
  "elevators": { "stories_served": null, "annual_kwh": null },
  "areas": [ { "type": "outdoor_walkway", "name": "Entry walk", "area_m2": 42.0 } ],
  "other_loads": [ { "name": "Pool pump", "annual_kwh": 2400, "in_conditioned_space": false, "source": "Datasheet" } ],
  "typed_kwh": { "interior_lighting": null, "exterior_lighting": null, "garage_lighting": null,
                 "plug_loads": null, "plug_loads_outside": null },
  "typed_source": null, "workbook_version": null }
```

- `method` is null (Automatic), `multifamily` or `single_family`. `elevators` is null for none.
- `areas` types: `elevator_cab`, `outdoor_stairs`, `outdoor_walkway`, `open_parking`.
- Fractions are 0 to 1. Areas are above 0. Energies are 0 or more. Stories are whole and at least 1.
- No payload reads as all defaults, with no elevators and empty lists.

Space extension `ph_composer.programs.common_area`, schema 1, export relevance `required`:

```json
{ "type": "indoor_corridor", "occupancy_sensor": false, "hours_per_day": null, "days_per_year": null,
  "lighting_w_m2": null, "plug_loads_kwh_m2": null }
```

- Types: `central_restroom`, `common_laundry`, `common_mail`, `common_office`, `elevator`, `equipment_room`,
  `indoor_corridor`, `multi_purpose`, `workout_room`, `other`.
- Null follows N-7 and 365 days. `other` follows nothing: hours and lighting power are required, plug loads read 0.
- Choosing no type stores `type` null and the rest at their defaults, which reads the same as no payload.

Programs already requires Zones, Spaces and Certification, so nothing new is required.

## The calculation

`Programs::Multifamily::Loads`, pure Ruby over plain values. The query and the export both call it.

1. **Dwellings.** For each Dwelling in the Segment, from its own records: units `n`, total bedrooms `b`, total iCFA
   `a` in ft². Bedrooms and iCFA are totals over the Dwelling's units, as `Derive.counts` has them. Use N-7's
   per-unit formulas in their summed form, as honeybee-ph's `phius_residential.misc_electrical`,
   `lighting_interior` and `lighting_exterior` do: the constant times `n`, then `b`, then `a`. Do not multiply `b` or
   `a` by `n`. `Derive.lighting_interior_kwh` exists; put the other three beside it, each citing N-7 and the
   honeybee-ph function.
   Interior fixtures are the typed percent, else each Dwelling's own: the iCFA-weighted mean over its Zones' Programs.
   The one percent the workbook takes is the mean of the Dwellings' percents, each weighted by the part of its formula
   that does not depend on fixtures (the constant times `n`, plus the area term). That reproduces the total. A mean
   weighted by iCFA alone does not.
2. **Common areas.** Each Space in a Zone with no Dwelling, with a type: lighting = hours × days × W/ft² × ft² /
   1000, times 0.9 with a sensor; plug loads = kWh/ft² × ft². The N-7 values live in one table, `common_area_types.rb`.
3. **Areas with no Space.** The same lighting formula. `elevator_cab` goes to interior lighting, the rest to
   exterior.
4. **Garage.** N-7's formula by unit, when included.
5. **Elevators.** The ENERGY STAR cell for the Segment's units (up to 6, 7 to 20, 21 to 50, over 50) and stories served
   (1 to 6, 7 to 20, 21 or more). An NA cell gives no value. Stories blank reads the Segment's `number_of_floors`;
   none there gives no value.
6. **Totals.** As the PRD lists, then the typed number where there is one, then rounded to whole kWh. A missing part
   makes its total missing, with every reason.

Not read: Zones left out of the export, and a Space whose floor area is unknown.

## Export path

The plan is worked out once in `ExportPlan` with the rest of the Program export.

- `ExportPlan.devices` leaves out `phius_mel`, `phius_lighting_interior`, `phius_lighting_exterior` and
  `phius_lighting_garage` for a Zone in a Multifamily Segment. `ExportPlan.lighting` writes no `device` there; the
  Program's watts stay for EnergyPlus.
- The Segment's first exported Zone by id carries the loads in its existing `devices` list. Each is a
  `custom_annual_lighting` or `custom_annual_mel` device through `EquipmentTypes.hbph`, quantity 1:

| Load | honeybee-ph class | Comment | In conditioned space | METr | WUFI type |
| --- | --- | --- | --- | --- | --- |
| Interior lighting | `PhCustomAnnualLighting` | Interior | yes | `tHdev` 17, `enDrU1` | 17 |
| Exterior lighting | `PhCustomAnnualLighting` | Exterior | no | 17 | 17 |
| Garage lighting | `PhCustomAnnualLighting` | Garage | no | 17 | 17 |
| Plug loads | `PhCustomAnnualMEL` | Plug loads | yes | 18, `enDrU1` | 18 |
| Plug loads outside | `PhCustomAnnualMEL` | Plug loads outside | no | 18 | 18 |

- Identifier: `<Segment export identifier>-multifamily-<load>`. It names the Segment, so a load is never added to
  another's.
- A device record gains an optional `watts`. Python uses it in place of `annual_avg_wattage`; these five send 0.
- A Room record gains an optional `plug_load_w`: its Dwelling's plug loads on that Dwelling's largest Room, or its own
  common-area plug loads, over 8,760 h. Python adds a plain `Process` with no `PhEquipment`. The rooms section's
  version goes to 2.
- `ph_composer.programs.export.rooms` claims both extensions through `entity_projections`, beside the two it claims now:
  `multifamily_loads` on the Segment kind from the Zones section, and `common_area` on the Space kind from
  `ph_composer.spaces.export.spaces`. Both are `required`, so a missing claim would block every export. The Spaces section
  already reads Spaces with the target kind and path a claim needs; its preflight must check the claimed payload the
  same way, and no feature has claimed a Space payload before, so test both.
  Its projection gains each exported Zone's Spaces, `{ id, path, name, number, weighted_area_m2 }`.
- `conformance`: each Multifamily Segment's loads are on one reloaded Room only, with their kWh, and no Room of that
  Segment holds one of the four single-family types.

## Stages

Each is one PR through `pr-loop`. Every stage bumps the API minor version in `shell/api.rb`, updates `context/` and
runs `make fixtures`.

### MF-01: records, calculation and reads

State: [PR #838](https://github.com/ph-composer/ph-composer-skp/pull/838). Changes from this plan are MF-C1 to MF-C3 in
DECISIONS.md: the rooms section already claims both extensions, and the gathering is `multifamily/reads.rb`. The
private test ran one case, the v24.0.2 workbook's own saved sample, and matched every compared result to 0.001 kWh.

- New: `features/programs/multifamily/{settings,common_areas,common_area_types,loads,elevators,workbook_list,
  declarations}.rb`.
- New participant `ph_composer.spaces.stage_extension` in `features/spaces/`, after Zones' `ExtensionStaging`: a
  namespace and whole payloads for named Spaces, checked by the installed validator, in the caller's proposal. Reuse
  the planning in `Authoring.update_metadata`. `common_areas.assign` calls it.
- Copying a Space or a Zone keeps the type. Splitting or deleting needs nothing.
- Ruby tests, pure: one Dwelling of one unit; one of eight units with mixed bedrooms, equal to eight single ones; a
  studio; every common-area type; a sensor; typed hours; Other complete and incomplete; every elevator cell and each
  NA; stories from the Segment; each missing value's reason; typed over; zero; rounding.
- Ruby tests, records: both validators, `assign` on many Spaces with one Undo step, a locked Zone, a Space copy.
- Workbook list: unit types merge at 1 ft²; a Space never shares a row; the Custom tab when a number is typed; the
  Elevator row with no cab area.
- Private test: `tests/multifamily_workbook_private_test.rb` after `tests/heat_pump_estimator_private_test.rb`. The
  gitignored `_private/phius_multifamily/` holds `MANIFEST.md`, `extract_cases.py` (openpyxl, saved values only, no
  names or paths) and `cases.json`. Each case is one filled-in workbook's inputs and saved results. The test compares
  each result to 0.001 kWh and skips, naming the manifest, when the file is absent. The extractor refuses a workbook
  with no saved results, and marks the parts a case cannot compare: yard loads, an NA elevator, a multiplier over 1.
- Docs: `context/CONTRACTS.md` ("Multifamily loads", under Occupancy), `UBIQUITOUS_LANGUAGE.md` (Common area, Plug
  loads, Multifamily method), `AGENT_INTERFACE.md`, `docs/AGENT_GUIDE.md`.

### MF-02: the export

State: [PR #840](https://github.com/ph-composer/ph-composer-skp/pull/840). Changes from this plan are MF-C4 to MF-C7 in DECISIONS.md: the rooms section goes to 4 and the set
points section, which carries the report's rows, to 3. The pure part is `multifamily/export_loads.rb`. The six cases
ran on PHX 1.61.26 and honeybee-ph 1.33.89, the current pins, with the plan's results; nothing upstream changed.

- Edit: `export_plan.rb`, `program_export.rb`, `export_preflight.rb`, `program_report.rb`, `program_sections.py`,
  `features/spaces/export.rb` (the projection), the runtime manifest.
- Ruby tests: each check in the PRD; the four device types gone and the appliances kept; the Set unchanged; a
  single-family Segment's records unchanged; a Multifamily and a non-residential Segment in one Model; a Zone in no
  Segment; the loads on one Zone.
- Python tests: `tests/python/test_multifamily_phx_round_trip.py` repeats the six cases above on the pinned PHX
  through METr and WUFI; conformance refuses a second copy and a single-family device.
- Goldens change for Models with more than one unit in a Segment. Review each against MF-D4.

### MF-03: the panel

- New: `html/features/programs/multifamily_section.js`, `common_areas_view.js`, with their cells and selection bar;
  add them to `html/index.html`. Load the `ph-composer-ui-polish` skill first.
- The section reads through `request.channel(session, send, label, "query.invoke")` and receives the answer through a
  section's `receive(state, draft, context)`. If FI-03 has not added `receive`, and moved `row` and `number` into
  Zones' dialog module, do both here as its plan describes.
- The results are for the saved settings. While the draft differs, say "Save to update the results."
- The view registers with `table_views` as `zones_view.js` does. Its section reads `ph_composer.spaces.all`, which the
  occupancy section already reads in the same refresh, so it adds no Model walk. Time it on the 200-Zone fixture and
  record it in the PR.
- JS tests: each method; non-residential; blank, typed and missing results; add and remove in both lists; unit
  conversion; a late answer; dispose while pending; an unreadable payload kept as stored; multi-select assign; the
  copied list.
- UI preview checks in light and dark, imperial and SI. `docs/PRODUCT.md` gets "Multifamily lighting and plug loads".

## SketchUp rows

Proposed ids; the stage adds them to `planning/native-acceptance/cases.json`. All need SketchUp.

| Id | Stage | Check | Needs |
| --- | --- | --- | --- |
| MF01 | MF-01 | Bridge: two Dwellings, a corridor and a laundry match the hand calculation | SketchUp, bridge only |
| MF02 | MF-03 | Give three Spaces a type from the selection bar; one Undo, Redo; copy a Zone and its Space keeps the type | SketchUp, panel |
| MF03 | MF-03 | Change a Dwelling's bedrooms and a corridor's floor: blank results follow, a typed one stays | SketchUp, panel |
| MF04 | MF-03 | Copy for the workbook, paste into a private copy, and the results agree | SketchUp, Excel, private workbook |
| MF05 | MF-03 | Import the METr file: the loads show once with their kWh, and the case total includes them | SketchUp, METr |
| MF06 | MF-02 | Bridge: on MF01's model, the preflight has no multifamily warning, and the METr export holds the three loads once on the Segment's first Zone and no single-family row | SketchUp, bridge only |

## Done when

#785's four wants hold, MF01 to MF05 pass or are listed as owed, and `context/CONTRACTS.md` holds the contract.

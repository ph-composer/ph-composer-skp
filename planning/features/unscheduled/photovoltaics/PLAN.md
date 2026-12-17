# Photovoltaic systems: build plan

DATE: 2026-12-16
STATUS: Implemented. PV-U1 and PV-U2 released; PV-01 merged ([PR #843](https://github.com/ph-composer/ph-composer-skp/pull/843)); PV-02 merged ([PR #844](https://github.com/ph-composer/ph-composer-skp/pull/844)); PV-03 implemented ([PR #846](https://github.com/ph-composer/ph-composer-skp/pull/846)); host rows PV01 to PV05 owed
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#776](https://github.com/ph-composer/ph-composer-skp/issues/776)

## What was checked

Run on 2026-12-16 on PHX 1.61.9 with honeybee-ph 1.33.77 (this repository's pins), and again on the current sources
of both with the same result. Two synthetic Rooms per Segment with no Spaces, written to HBJSON, read back, and sent
through PHX to METr and WUFI. All numbers are invented.

| Case | Result |
| --- | --- |
| Two arrays on one Room | Two devices in METr and in WUFI, each with its own name, size, production and factor |
| The same two on both Rooms | Two devices: PHX skips an identifier it has already read |
| Two Segments, arrays on the first | Only that case has them |
| One identifier with two productions | One device, with one of the two. Nothing warns |
| Production 0 | METr gets `NaN`, which its data check refuses elsewhere |
| PHX's device set to off-site, calculator, off-site kind 3 | WUFI is right. METr has `sitePV` 2, `suPV` 3, `ouPV` 2: the last two are in each other's place |

METr v1.98/2.75's own field list, read the same day:

| Key | Label | Options |
| --- | --- | --- |
| `sitePV` | Location | 1 On-site, 2 Off-site |
| `suPV` | Onsite utilization | 1 User defined, 2 PV utilization calculator |
| `ouPV` | Utilization | 1 Directly owned off-site, 2 Community, 3 Virtual power purchase agreement, 4 RECs |
| `aSizePV` | Array size | In kW |
| `renEnPV` | Photovoltaic / renewable energy | Annual total |
| `sUtilPV` | Utilization factor | Fraction |

PHX's reference files confirm the swap. WUFI-Passive's own METr export of `Multi_Room_Complete` has `suPV` 2 and `ouPV` 1
from `SelectionOnSiteUtilization` 2 and `SelectionUtilization` 1. PHX's METr file for the same model has them reversed.
Because PHX's defaults are 2 and 1, every PHX file today reads "User defined" in METr, so a typed factor works.

## Records

Equipment kind `ph_composer.mechanical.photovoltaic`, prefix `pva`, schema 1, in `features/mechanical/photovoltaics/`:
the shared name, notes, datasheet links and source; `manufacturer`, `model`; and

- `capacity_kw`: above 0, or null.
- `annual_production_kwh`: 0 or more, or null.
- `utilization_factor`: 0 to 1, or null.
- From PV-03: `location` (`on_site`, `off_site`; default `on_site`), `onsite_method` (`entered`, `calculator`; default
  `entered`), `offsite_kind` (`owned`, `community`, `virtual_ppa`, `recs`, or null). The values that do not apply stay
  stored and are not read, as an outdoor heat pump's ratings do.

Segment extension `ph_composer.mechanical.segment_photovoltaics`, schema 1, export relevance `required`, in
`features/mechanical/segment/photovoltaics.rb`:

```json
{ "array_ids": ["pva_Ab12Cd34Ef56"] }
```

Each id is a declared `many` reference to the array kind. No payload reads as an empty list. It is its own extension
because its own export section claims it.

## Export path

Ruby section `ph_composer.mechanical.export.photovoltaics` requires the Zones section and claims the extension through
`entity_projections` on the Segment kind. `PhotovoltaicPlan` is pure Ruby and gives one record per complete array:
`{ id, zone_id, segment, identifier, display_name, values, user_data }`. `zone_id` is the Segment's exported Zone with
the lowest id. `identifier` is the array's id.

Python `PhotovoltaicSection` in `mechanical_sections.py` attaches at `ROOM`, builds one `PhPhotovoltaicDevice` per record
and calls `room.properties.ph_hvac.add_renewable_device`. Result rows and `conformance` follow `PumpSection`, and no
second Room may hold the same array.

| Value | honeybee-ph | METr | WUFI XML |
| --- | --- | --- | --- |
| Name, with capacity | `display_name` | `n` | `Name` |
| Capacity, kW (0 when blank, which METr gets as `NaN`) | `array_size` | `aSizePV` | `ArraySizePV` |
| Annual production | `photovoltaic_renewable_energy` | `renEnPV` | `PhotovoltaicRenewableEnergy` |
| Factor; 1.0 for the calculator or off-site | `utilization_factor` | `sUtilPV`, `sUtilPVro` | `OnsiteUtilization` |
| Location (PV-03) | `location_type` (PV-U1) | `sitePV` | `SelectionLocation` |
| On-site method (PV-03) | `onsite_utilization_type` (PV-U1) | `suPV` | `SelectionOnSiteUtilization` |
| Off-site kind (PV-03) | `offsite_utilization_type` (PV-U1) | `ouPV` | `SelectionUtilization` |

`percent_coverage` stays at honeybee-ph's 1.0.

## Stages

Each is one PR through `pr-loop`. Every Composer stage bumps the API minor version in `shell/api.rb`, updates `context/`
and runs `make fixtures`.

### PV-01: record, Segment, export and checks

State: merged, [PR #843](https://github.com/ph-composer/ph-composer-skp/pull/843). Bridge-only host row PV01 owed. Departures are DECISIONS.md PV-D14 to PV-D16.

- New: `features/mechanical/photovoltaics/{schema,reads}.rb`, `segment/photovoltaics.rb`,
  `photovoltaic_plan.rb`, `photovoltaic_export.rb`, `declarations/photovoltaics.rb`.
- Edit: `install.rb`, `preflight.rb`, `codes.rb`, `locate.rb`, the report, `mechanical_sections.py`, `composition.py`, the
  runtime manifest.
- Create, duplicate and `assign` stage the Segment payload through `ph_composer.zones.stage_extension`, in the same
  proposal as the record. `assign` takes the id out of any other Segment's list first. Delete follows
  `Serves::Operations.delete` with Segments in place of Zones, and always clears.
- Ruby tests: the validators; create in the default Segment; move between two Segments in one Undo step; duplicate; delete;
  a Segment removed with an array; each check; a payload written by the metadata action that puts one array in two
  Segments; names with and without "kW" and a maker; a Segment with no exported Zone; `user_data`.
- Python tests: the section, and `tests/python/test_photovoltaics_phx_round_trip.py` with the first three cases above in
  METr and WUFI, on a Room with Spaces and one without, in a residential and a non-residential Segment.
- Docs: `context/CONTRACTS.md` (Mechanical equipment), `UBIQUITOUS_LANGUAGE.md` (Array, Capacity, Utilization factor),
  `AGENT_INTERFACE.md`, `docs/AGENT_GUIDE.md`.

### PV-02: the panel

State: merged, [PR #844](https://github.com/ph-composer/ph-composer-skp/pull/844). Host rows PV02 to PV04 owed. Departures are DECISIONS.md PV-D17
to PV-D19.

- New: `html/features/mechanical/photovoltaics.js` on `equipment_table.js`, after `pumps.js`; add it to `html/index.html`.
  Building Segment is a select cell in place of the Serves chips. kW and kWh/yr use the kit's power and energy fields,
  or gain one in `fields.js`.
- Locate: add the Array kind to `Locate::ITEMS` as `photovoltaic_ids` once the table accepts it, so preflight rows
  about an Array carry `locate` (left out of PV-01, which has no table to open).
- Tests: blank, 0 and typed values; percent; a Segment change and its refusal; the credited column; Locate; read-only
  state. UI preview checks in light and dark. `docs/PRODUCT.md` gets "Add photovoltaics".

### PV-U1: honeybee-ph

- `honeybee_phhvac/renewable_devices.py`: `location_type`, `onsite_utilization_type` and `offsite_utilization_type`, each
  an int or None, default None, with METr's numbers. `to_dict` writes them; `from_dict` reads a missing key as None;
  `duplicate` copies them. Follow the `hbjson-serialization-contract` and `ironpython-27-compatibility` skills.
- Correct `array_size`'s description from m² to kW.
- Tests: round trip with and without values, an old file, duplicate. Merging publishes a release.

### PV-U2: PHX

- Start with a failing test: a device with the three values set to 2, 2 and 3 gives METr `sitePV` 2, `suPV` 2, `ouPV` 3.
- `model/hvac/renewable_devices.py`: the three types may be None, and default to None.
- `from_HBJSON/create_hvac.py`: copy the three from honeybee-ph.
- `to_METr_JSON/metr_schemas.py`: `suPV` takes the on-site method and `ouPV` the off-site kind. With None write today's 1,
  1 and 2. `to_WUFI_XML/xml_schemas.py`: with None write today's 1, 2 and 1.
- No HBJSON that exists today changes, so every reference file made from HBJSON stays the same. A METr file made from a
  WUFI XML does change, because the XML states its choices: it then matches WUFI-Passive's own export. That includes an
  XML PHX itself wrote, which states method 2, the calculator. Say so in the release note.
- Record the six keys in `context/METR.md`. Needs PV-U1 released. Merging publishes a release.

### PV-03: location and method

State: implemented, [PR #846](https://github.com/ph-composer/ph-composer-skp/pull/846). Host row PV05 owed. No pin moved: PHX 1.61.26 and honeybee-ph 1.33.89 already carry
PV-U1 and PV-U2 (PV-D20). Departures are DECISIONS.md PV-D21 to PV-D27.

- Move both pins. Add the three fields to the record, operations, plan, Python section, table and report, and the
  program checks.
- Mechanical requires `ph_composer.certification`; `tests/mechanical_dependency_test.rb` states the new list. The checks
  read the Segment's category and whether the program's id ends in `_core`.
- A calculator or off-site array is complete without a factor. An off-site array with no kind is incomplete.
- Tests: each location and method through METr and WUFI; switching back keeps the typed factor; each check; a PV-01
  record with none of the new fields reads as on-site with an entered factor.

## SketchUp rows

Proposed ids; the stage adds them to `planning/native-acceptance/cases.json`. All need SketchUp.

| Id | Stage | Check | Needs |
| --- | --- | --- | --- |
| PV01 | PV-01 | Bridge: create two arrays, move one to another Segment, export; each is in one case | SketchUp, bridge only |
| PV02 | PV-02 | Add an array, type its values, one Undo, Redo; delete its Segment and see the warning | SketchUp, panel |
| PV03 | PV-02 | Duplicate and delete; the Segment's list follows; save, close and reopen | SketchUp, panel |
| PV04 | PV-02 | Import the METr file: one device per array, kW, production and factor right; it calculates and the source energy drops. Include an array with no capacity; if METr refuses it, a blank capacity leaves the array out | SketchUp, METr |
| PV05 | PV-03, before it merges | The same with the calculator and with each off-site kind, under a CORE and a ZERO program. Compare the credited energy with production times N-4.2's factor | SketchUp, METr |

## Found outside this plan

- The Grasshopper component Create PV System reads the array size as m². It should be kW. Not in Ed's upstream
  authorization, which covers honeybee-ph and PHX.
- PHX's `PhxDevicePhotovoltaic.__add__` returns itself plus the other device, so it would never finish. Nothing
  reaches it today, because PHX skips a repeated identifier first.

## Done when

#776's wants hold, PV01 to PV05 pass or are listed as owed, and `context/CONTRACTS.md` holds the contract.

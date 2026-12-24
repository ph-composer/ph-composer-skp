# Window comfort and condensation checks: build plan

DATE: 2026-12-16
STATUS: Scoped. No stage started
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#796](https://github.com/ph-composer/ph-composer-skp/issues/796)

## What was checked

Read in the Guidebook and in the code. Nothing was run in SketchUp.

| Fact | Where | Consequence |
| --- | --- | --- |
| The comfort formula, its film and its indoor temperature are printed; 10 to 16 ft is not covered | N-3, p. 209 | Implement the print, bracket the rest |
| The required fRsi is looked up in Phius's tool | 1.4.2.6, p. 51 | A typed setting |
| `heating_99_c` is stored with the design temperatures | `ph_composer.climate.design_temperatures.get` | Read it through Climate's query |
| The station reader takes monthly air and dew point and peak loads, no 99% value | `climate/stations/phius_station_file.rb` | Never substituted |
| Each Element's `uw_w_m2k` is worked out without installation losses | `windows/types/thermal.rb` | The U-value compared |
| `units.outlines` gives the outline of the whole Unit only | `windows/units/outlines.rb` | A read per lite is needed |
| `spaces.floor_segments.list` has `loops_m`, in pages | `spaces/declarations/spaces.rb` | Add its unpaged form; each page walks the Model again |
| No Zones read gives a Face's outline | `zones/declarations/faces.rb` | Add one for Floor Faces |
| A library Frame is compared by its whole field list | `windows/library_kinds.rb` | A new Frame field must not make imported Frames read as changed |
| The Windows page has three fixed sub-tabs | `html/features/windows/editor.js` | It needs a way to register another |

## Records

**Settings**: dictionary `ph_composer.window_comfort_settings` through `ModelSettings`:
`{ "required_frsi": null, "required_frsi_note": "" }`. The value is above 0 and below 1.

**Extension** `ph_composer.window_comfort.unit` on a Window Unit, schema 1, export relevance `local_only`:

```json
{ "window_type_id": "wnt_Ab12Cd34Ef56", "lites": { "wel_Ab12Cd34Ef56": {
  "comfort_exemption": "ada_door", "condensation_by": "whole_door", "head_height_m": 2.4, "rated_u_w_m2k": 1.2 } } }
```

- `comfort_exemption`: `not_regularly_occupied`, `ada_door`, `perimeter_heat`. `condensation_by`: `whole_door`, `test`.
  `head_height_m` and `rated_u_w_m2k` are above 0. Every key is optional.
- A key for an Element the Window's Type no longer has is ignored, and is dropped at the next write.
- `window_type_id` is the Type the values were entered against. Two Types may use one Element id, so the payload is
  ignored once the Window has another Type.
- It is written with the existing `ph_composer.windows.units.update_metadata`, in one batch and one Undo step.
- Export lists each Unit that carries it under `export.metadata_omitted`, as for any local data. The Export tab shows
  that as one line.

**Frame**: one optional field `frsi`, 0 to 1, null by default. It is not a required thermal input: leave it out of the
test that refuses a replacement product (`products/operations.rb`). It joins the library file as an optional field.

## Reads

| Name | Kind | Answer |
| --- | --- | --- |
| `ph_composer.windows.units.lites.list`, `.all` | query | Per glazed Element of each placed Unit: `unit` reference, `element_id`, `zone_id`, `type_name`, `outline_m` (world), `area_m2`, `uw_w_m2k`, `ug_w_m2k`, `frames` (`uf_w_m2k`, `frsi` by side), `findings` |
| `ph_composer.spaces.floor_segments.all` | query | `floor_segments.list` unpaged |
| `ph_composer.zones.faces.floors.list`, `.all` | query | Each Floor Face's reference and `loops_m` (world) |
| `ph_composer.window_comfort.lites.list`, `.all` | query | The results below, with `counts` and `inputs` |
| `ph_composer.window_comfort.settings.get`, `.update` | query, action | The settings |
| `ph_composer.window_comfort.table.export` | file export | Writes the CSV; `approval` kind `save_file` |

Each `.all` is marked `bounded: false` and names its `.list`, as `units.all` does. The check calls each `.all` once, so
the Model is walked once per read.

A `lites` row: `unit`, `element_id`, `name`, `zone_name`, `space_name`, `head_height_m`, `head_source` (`typed`,
`space_floor`, `zone_floor`, null), `crosses_floor`, `u_w_m2k`, `u_source` (`calculated`, `rated`), `u_allowed_w_m2k`,
`comfort`, `comfort_reason`, `frame_frsi`, `frame_source` (`entered`, `estimated`), `glass_frsi`, `condensation`,
`condensation_reason`. In the bracket `u_allowed_w_m2k` is the low limit.

Results: `pass`, `fail`, `check`, `not_checked`, `exempt`, and `shown_by_test` for condensation.

## Calculation

Pure Ruby over detached values, in `features/window_comfort/`.

1. **`criteria.rb`**. Constants in the Guidebook's units, each with its section. Convert the inputs, calculate, convert
   the answer. 1 Btu/hr·ft²·°F is 5.678263 W/m²K.

   | T99 | Head height | U allowed, Btu/hr·ft²·°F | W/m²K |
   | --- | --- | --- | --- |
   | 10 °F | 1 ft | 0.3099 | 1.760 |
   | 10 °F | 7 ft | 0.2215 | 1.258 |
   | 10 °F | 8 ft | 0.2042 | 1.159 |
   | 10 °F | 10 ft | 0.1696 | 0.963 |
   | 10 °F | 16 ft | 0.1398 | 0.794 |

   fRsi is `1 − 0.74 × U` with U in Btu/hr·ft²·°F: 1.0 W/m²K (0.1761) gives 0.8697, and 2.0 W/m²K gives 0.7394.

   At a T99 of 68 °F or above there is no limit and every lite passes. Compare unrounded values.
2. **`head_height.rb`**. The PRD's four steps. Distance in plan is from the midpoint of the lite's bottom edge to the
   floor's outline, 0 inside it. A floor counts at 1.0 m or less. Floors are horizontal; use the mean height of the loop.
   `crosses_floor` is true when another near floor lies more than 0.3 m above the lite's bottom and below its head.
3. **`check.rb`**. Exemption, then missing inputs, then the limits. Order decides the reason shown, so test it.

## Stages

Each is one PR through `pr-loop`. Every stage bumps the API minor version in `shell/api.rb`, updates `context/` and runs
`make fixtures`.

### WC-01: the reads and the Frame's factor

- New: `windows/units/lites.rb`; the Spaces and Zones reads in their own declarations.
- A lite's outline is its pane in the Type's plan, placed by the Unit's transform, as the Colour-by marks are. A Unit
  whose definition no longer matches its Type has no outline and a finding.
- Edit: `windows/products/schema.rb`, `library_kinds.rb`, the Frames table.
- Tests: a mulled Type with an Empty element; a Unit in a rotated and mirrored Group; a Unit made unique; a missing Uf.
  The unpaged reads equal their pages joined. A Frame without `frsi` still reads; an imported Frame from an older
  library file still reads as unchanged; a replacement without `frsi` is accepted; the library round trip.

### WC-02: the check

- New: `features/window_comfort/{install,codes,settings,unit_values,criteria,head_height,check,reads}.rb`. It requires
  Windows, Zones, Spaces and Climate.
- Tests, pure: the table above in both unit systems; 10 ft and 16 ft exactly; each side of both limits in the bracket; a
  sloped lite; the cap; T99 at and above 68 °F.
- Tests, height: a Space floor; a raised floor; a door 0.1 m below the floor; a two-storey Zone with and without Spaces; a
  lite across an upper floor; a lite with no floor near; a typed height.
- Tests, results: each exemption; perimeter heat at 6 ft and just over; whole door; test rating; a Frame value over an estimate; four Frames with one blank; the
  0.02 band; each missing input; a Zone in no Building Segment.
- A Model with these values still exports, with the metadata note.
- **Private comparison**: `tests/ruby/window_comfort_private_test.rb`, on the pattern of
  `tests/ruby/heat_pump_estimator_private_test.rb`. It reads `_private/window_comfort/cases.json` and skips when that is absent.
  A case is the tool's version, the 99% temperature, a head height, the U-value the tool allows and the one it accepts or
  refuses. Outside the bracket, cases in imperial units agree to the tool's displayed digits. N-3
  prints its rule in imperial units only, so cases in SI agree within 1%, and the test prints how far off the worst is. Inside
  the bracket the tool's value lies between the two limits, with the same 1% in SI. `criteria.rb` follows what N-3 prints. A
  case that disagrees is reported; the code is never changed to match the tool. Failure messages name the case number only, never a value.
  The test's own header says how a person makes the cases from a saved copy of the tool, since `_private/` is in no
  commit: at least
  three locations, five heights each, in both unit systems. No case value goes in a PR.
- Docs: `context/CONTRACTS.md` ("Window comfort"), `UBIQUITOUS_LANGUAGE.md` (Lite, Head height, Required fRsi),
  `AGENT_INTERFACE.md`, `docs/AGENT_GUIDE.md`.

### WC-03: Colour by

- New: `features/window_comfort/colour_modes.rb`, modes `ph_composer.window_comfort.by_comfort` and `.by_condensation`.
- One entry per lite: no `entity`, the lite's outline in `derived` converted to inches, and the Unit's `path` for
  visibility. `not_checked` is `state: :incomplete`. A legend row frames its lites and selects nothing, which the service
  already allows for shapes.
- Tests: entries and colours for each result; a mixed Window gives two colours; a hidden tag; the projection reads only
  registered queries.

### WC-04: the tab

- Edit `html/features/windows/editor.js`: build the sub-tabs from its own three and any registered with
  `registerSurface({ id, label, order, build })`, as `library/section.js` does for Library surfaces. Document it in
  `context/EXTENSIBILITY.md`.
- New: `html/features/window_comfort/checks.js`, with `table.js`; the CSV writer `features/window_comfort/table.rb`.
- Ask for `lites.all` on open and on a new revision while open; drop an answer that arrives after a later request.
- A CSV cell that begins with `=`, `+`, `-` or `@` and is not a number gets a leading apostrophe.
- JS tests: each result and tooltip; no 99% temperature; no required fRsi; both unit systems; each filter; a change over
  several rows sent as one batch; mixed values in the bar; dispose while pending.
- UI preview checks in light and dark at the three panel sizes. `docs/PRODUCT.md` gets "Check windows for Phius".
- Time `lites.all` on the largest synthetic fixture and record it in the PR. Over 1 s, read only Zones that hold Windows.

## SketchUp rows

Proposed ids; the stage adds them to `planning/native-acceptance/cases.json`. All need SketchUp.

| Id | Stage | Check | Needs |
| --- | --- | --- | --- |
| WC01 | WC-03 | A mulled Window with a failing top lite: two colours, the right counts, nothing left after turning it off | SketchUp, viewport |
| WC02 | WC-04 | Type the required fRsi, exempt two lites, one Undo each, Redo; save, close, reopen | SketchUp, panel |
| WC03 | WC-04 | Export the table through the native Save dialog; open it in a spreadsheet | SketchUp, panel |
| WC04 | WC-04 | A two-storey Zone with Spaces: heights match a measurement made in the Model | SketchUp, panel |

## Done when

#796's wants hold, WC01 to WC04 pass or are listed as owed, the private comparison has run once on a computer that holds
the cases, and `context/CONTRACTS.md` holds the contract.

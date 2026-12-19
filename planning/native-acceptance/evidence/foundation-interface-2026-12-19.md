# Foundation interface in SketchUp 2026 and METr

On 2026-12-19, the five [foundation interface cases](../../archive/foundation-interface/PLAN.md#sketchup-rows) (`FI01` to `FI05`) ran on SketchUp 26.1.188 (macOS 26.7.1, Ruby 3.2.2) with synthetic fixtures. Raw models, screenshots, exports and traces remain local outside the repository.

## Build provenance

- `FI01` to `FI04` ran on `main` commit `0c47acdbe038` (`build e80e4accd0c1`, RBZ SHA-256 `6913fa7f1f7c6f129bb9e00c8f5f45cf5bd5da75d6780da392322ab7b58e5002`, `PHX 1.61.28`, `honeybee-ph 1.33.91`). None of their `cases.json` dependency paths changed in `d94fce2a8a68`.
- `FI05` Run 1 ran on `0c47acdbe038` (`PHX 1.61.28`) and failed live METr v1.98/2.75 import validation (see below).
- Commit `d94fce2a8a68` on branch `test/issue-782-foundation-acceptance` pinned and vendored `PHX 1.61.29` (`PH-Tools/PHX#250`, keeping `honeybee-ph 1.33.91`). `FI05` Run 2 passed on `d94fce2a8a68` (`build 37e953da3121`, RBZ SHA-256 `7292e412ebb1c3469699c05518bcd7c42f48e9155028a55efe57a19650a47262`).

## Results summary

| Case | Control | Build / commit | Result |
| --- | --- | --- | --- |
| `FI01` | Bridge | `e80e4accd0c1` / `0c47acdbe038` | Pass (3/3 assertions) |
| `FI02` | Bridge + Codex CU (`gpt-6.3-astra`, `@oai/sky`) | `e80e4accd0c1` / `0c47acdbe038` | Pass (3/3 assertions) |
| `FI03` | Bridge + Codex CU (`gpt-6.3-astra`, `@oai/sky`) | `e80e4accd0c1` / `0c47acdbe038` | Pass (2/2 assertions) |
| `FI04` | Bridge + Codex CU (`gpt-6.3-astra`, `@oai/sky`) | `e80e4accd0c1` / `0c47acdbe038` | Pass (3/3 assertions) |
| `FI05` Run 1 | Codex CU + live METr v1.98/2.75 | `e80e4accd0c1` / `0c47acdbe038` (`PHX 1.61.28`) | Fail (11 foundation errors in METr) |
| `FI05` Run 2 | Codex CU + live METr v1.98/2.75 | `37e953da3121` / `d94fce2a8a68` (`PHX 1.61.29`) | Pass (2/2 assertions, 0 errors in METr) |

## FI01: suggestions, preflight, blank export and 200-Zone timing

Fixture: two adjacent `5 x 8 x 2.5 m` Zones (`Zone A` and `Zone B`) in one Building Segment, solved `Surface` party wall, Ground floor and exterior Ground Walls, and one `0.3 m` Assembly (`r_construction_m2k_w: 3.75`).

- `FI01/suggest-and-preflight`: `foundation_interface.export_preflight` warned `foundation_interface.missing` with locate command `ph_composer.foundation_interface.locate`. `segment.suggest(["heated_basement"])` returned `floor_area_m2: 69.56`, `exposed_perimeter_m: 33.6`, `depth_below_grade_m: 2.5`, `floor_u_w_m2k: 0.2551`, `wall_u_w_m2k: 0.2577`, `wall_thicknesses_m: [0.3]`, `floor_count: 2`, `unreadable: null`, and `ground: {face_count: 8, floor_count: 2, floor_area_m2: 80.0, wall_count: 6}`. With `["slab_on_grade"]`, it returned `80.0`, `36.0`, and `0.2551`. Saving one `slab_on_grade` cleared the warning and one `Sketchup.undo` restored it. Saving two slabs with the second `floor_u_w_m2k: null` warned `foundation_interface.value_missing` and exported only `Slab on grade 1` (`typFound: 3`, `flSArea: 50.0`, `slabFlU: 0.2`, `flPer: 30.0`, `flSlabTs: 6`, `posPerIns: 1`).
- `FI01/blank-basement-metr-export`: Saving one `heated_basement` with all five values `null` cleared preflight (`0` findings). METr export completed with `0` warnings and `0` errors; `lFoundPH` held one `Heated basement` (`typFound: 1`, `flSlabTs: 6`, `posPerIns: 1`, `flSArea: 69.56`, `flPer: 33.6`, `bmentDepth: 2.5`, `bmentFlU: 0.2551`, `slabFlU: 0.2551`, `bmentWU: 0.2577`), and the HTML export report listed all five values from `Model`.
- `FI01/large-v1-timing`: Measured panel closed on a bare 200-Zone, 1,200-Face layout (200 Ground floors, 440 Ground Walls, `0.3 m` Assembly; `unreadable: null`, `floor_area_m2: 12895.2`, `exposed_perimeter_m: 4992.0`, `depth_below_grade_m: 3.0`, `floor_u_w_m2k: 0.2551`, `wall_u_w_m2k: 0.2577`). Windows, Spaces and mechanical items were skipped because of a pre-existing tooling bug noted below.

| Call (3 runs, panel closed) | Runs (ms) | Median (ms) |
| --- | --- | ---: |
| `segment.suggest(["heated_basement"])` | `195.68, 164.31, 193.51` | `193.51` |
| `segment.suggest(["heated_basement", "slab_on_grade", "suspended_floor"])` | `98.05, 97.14, 93.89` | `97.14` |
| `foundation_interface.export_preflight` | `92.89, 97.56, 98.75` | `97.56` |

## FI02: add, type, save, reopen, Undo and Redo

Panel opened at `1080 x 780` in SI units on the two-Zone basement fixture.

- `FI02/empty-and-add-basement`: Foundation showed `This Segment has 80 m² of Ground floor and no foundation interface.` Clicking **Add foundation interface** started `Heated basement` with placeholders `69.56 m²`, `0.255 W/(m² K)`, `33.6 m`, `2.5 m`, `0.258 W/(m² K)` and help text `From 2 Ground floors in 2 Zones. Measured to the inside of the basement walls, 0.3 m thick.`
- `FI02/type-depth-save-reopen`: Typing `2.8` in **Mean depth below grade** and clicking **Save** closed the dialog. Reopening showed `2.8` in entered text while the other four fields remained muted placeholders. Bridge `segment.get` confirmed `depth_below_grade_m: 2.8` and the other four values `null`.
- `FI02/undo-redo`: Native `Cmd+Z` reverted revision `2` to `3` (`stored: false`, `interfaces: []`); native `Cmd+Shift+Z` moved revision `3` to `4`, restoring `heated_basement` with `depth_below_grade_m: 2.8`.

## FI03: blank follows, typed stays

Started from a copy with a blank `heated_basement` saved.

- `FI03/blank-depth-follows`: Reclassifying one `20 m²` exterior Ground Wall to Outdoors moved `segment.suggest` `depth_below_grade_m` from `2.5` to `1.9444 m`. Reopening the Foundation section displayed `1.94 m` as the muted placeholder (SI length display rounds to two decimal places). Then `2.8 m` was typed and saved.
- `FI03/typed-depth-stays`: Reclassifying a second `12.5 m²` exterior Ground Wall to Outdoors dropped `segment.suggest` `depth_below_grade_m` to `1.5972 m`. Reopening the Foundation section kept the entered `2.8 m` unchanged.

## FI04: Export warning and Locate

Fixture added a second Building Segment (`Annex`) with Ground Faces and no foundation interface.

- `FI04/warning-on-export-tab`: Export showed `Worth checking · 22 findings` containing `foundation_interface.missing` for `Annex` with **Locate** and **Open Zones** buttons.
- `FI04/locate-opens-settings`: Clicking **Locate** switched the panel to Zones and opened `Annex`'s Building Segment settings dialog.
- `FI04/warning-clears-after-add`: Clicking **Add foundation interface** and **Save** stored a blank `heated_basement`. Returning to Export refreshed to `Worth checking · 21 findings` with the `Annex` foundation warning gone, and `foundation_interface.export_preflight` returned `0` findings.

## FI05: native Export METr and live METr v1.98/2.75 import

Fixture held the two-Zone `Building` Segment (`Heated basement` with all five values `null` from `Model`, plus `Suspended floor` with five entered values `20.0`, `0.15`, `18.0`, `0.6`, `0.3` and two defaults `5.678`, `0.0`) and an `Unheated Garage` Attached Zone on one `5 x 2.5 m` exterior Wall. Run 2 also added one synthetic Ventilator (`Synthetic ERV`, sensible `0.75`, latent `0.65`, `0.45 Wh/m³`) serving `Zone A` and `Zone B` so METr's ventilation check did not block calculation. All METr loads were local only (`Project > Locally > Load`, **Store & Sync in the cloud** unchecked throughout).

### Run 1 on PHX 1.61.28 (fail)

Native export wrote both interfaces once on `Building` and none on `Unheated Garage`, but `PHX 1.61.28` emitted `idZrel: 1` and legacy `{sel, val, iV}` dicts instead of native METr ArDF lists. On import into METr v1.98/2.75:

- `Heated basement` displayed all five fields as `Setting way: Detected` with wrong IP values (`861.113 ft²`, `0.0458`, `144.357 ft`, `5.774 ft`, `0.0458`).
- `Suspended floor` displayed the expected IP values as `User defined` with blank `Related to zone`.
- METr reported 11 foundation errors (`No data or invalid format`) and 1 fixture error (`Room: 1-Space A, not assigned to mechanical ventilation`), leaving Results empty.

### Run 2 on PHX 1.61.29 (pass)

Upgrading and vendoring `PHX 1.61.29` (`PH-Tools/PHX#250`, commit `d94fce2a8a68`) changed METr output to write `typFoundSel: 6` on each zone, `idZrel: -1` (`Not related to zone`) on every `lFoundPH` entry, and native ArDF user-defined lists `[[[val, 1, 0, 0]], 0]`.

- `FI05/export-metr-with-attached-zone`: Native **Export METr...** reported `Last export: METr file, HBJSON and Export report created.` and wrote `fi05.metr.json` (83,283 B), `fi05.hbjson` (55,504 B) and `fi05-export-report.html` (90,496 B). The JSON confirmed `Zone Building` had `typFoundSel: 6`, `Heated basement` (`typFound: 1`, `idZrel: -1`, `flSlabTs: 6`, `posPerIns: 1`, `69.56`, `0.2551`, `33.6`, `2.1528`, `0.2577`) and `Suspended floor` (`typFound: 4`, `idZrel: -1`, `flSlabTs: 6`, `posPerIns: 1`, `20.0`, `0.15`, `18.0`, `0.6`, `0.3`, `5.678`, `0.0`) with native ArDF lists, `Unheated Garage` had `lFoundPH: []`, and `HVAC` held `Synthetic ERV`. The HTML report read `Converted by PHX 1.61.29, honeybee-ph 1.33.91.` and listed all 12 Foundation rows with their `Model`, `Entered` or `Default` source.
- `FI05/metr-import-and-calculate`: In METr v1.98/2.75 (IP units), both interfaces showed `Related to zone: Not related to zone` and `Setting way: User defined` on every parameter. `Unheated Garage` had only the **General** tab and no **Foundation interface** tab. METr calculated automatically with status `PH case: 1, OK/Warning(s)`, `0` errors, `12` non-foundation fixture warnings (bedrooms, verification targets, overheating, infiltration, un-ducted ventilation, missing DHW distribution, cooling coverage), and populated Results (`Heating demand 27.7 kBtu/ft²yr`, `Cooling demand 3.17 kBtu/ft²yr`, `Heating load 24 Btu/hr ft²`, `Cooling load 4.82 Btu/hr ft²`, `Site energy 11.59 kBtu/ft²yr`; `Source energy Infinity kWh/Person yr` because the bare fixture has zero occupants).

| Heated basement (IP) | Displayed value | Setting way |
| --- | ---: | --- |
| Floor slab area | `748.738 ft²` | User defined |
| U-Value of basement slab | `0.0449 Btu/hr ft² °F` | User defined |
| Floor slab perimeter (P) | `110.236 ft` | User defined |
| Depth of basement slab below grade | `7.063 ft` | User defined |
| U-Value of basement wall | `0.0454 Btu/hr ft² °F` | User defined |

| Suspended floor (IP) | Displayed value | Setting way |
| --- | ---: | --- |
| Floor / Ceiling area | `215.278 ft²` | User defined |
| U-value ceiling to unheated cellar | `0.0264 Btu/hr ft² °F` | User defined |
| Floor slab perimeter (P) | `59.055 ft` | User defined |
| Height of crawlspace wall above grade | `1.969 ft` | User defined |
| U-Value of crawlspace wall | `0.0528 Btu/hr ft² °F` | User defined |
| U-Value of crawlspace floor | `1 Btu/hr ft² °F` | User defined |
| Crawlspace vent openings | `0 ft²` | User defined |

## Notes and follow-ups

- Pre-existing tooling bug (not modified here): `tools/hostkit/versions_fixture.rb:493` (`zone_groups`) enumerates `Sketchup.active_model.entities` rather than inside the `"Building"` Group created by `zones.make`, so it stopped at the `windows` step when building `large-v1`. `FI01/large-v1-timing` therefore ran on the bare 200-Zone, 1,200-Face layout.

## Branch host closeout

After installing `d94fce2a8a68` (`build 37e953da3121`, `manifest f06fbf4e1c34`), `acceptance_run.py package` matched all `1,045` installed entries against `dist/ph_composer.rbz` (`7292e412ebb1c3469699c05518bcd7c42f48e9155028a55efe57a19650a47262`) with zero mismatches and zero extras. A fresh SketchUp 26.1.188 process (PID `85012`) loaded `extension_loaded` with `build: 37e953da3121`, `commit: d94fce2a8a68`, `manifest: f06fbf4e1c34` on a disposable copy of the blank test model, and quit cleanly.

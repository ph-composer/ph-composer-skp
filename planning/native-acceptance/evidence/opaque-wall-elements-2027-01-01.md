# Opaque wall elements in SketchUp 2027 and METr (`OE01` to `OE05`)

DATE: 2027-01-01
STATUS: Complete. All five cases pass (`OE01` to `OE05`); `OE04` passed on Run 2 after [#1122](https://github.com/ph-composer/ph-composer-skp/issues/1122) ([PR #1123](https://github.com/ph-composer/ph-composer-skp/pull/1123)) fixed SketchUp 2027 viewport repaint on in-place Window definition rewrites and Undo/Redo.
AUTHOR: Ed May, BLDGTYP, with Antigravity (Gemini 4 Neon) and Codex (GPT-6.3-Astra)
ISSUE: [#786](https://github.com/ph-composer/ph-composer-skp/issues/786)

The five [opaque wall element cases](../../archive/opaque-wall-elements/PLAN.md#sketchup-rows) ran on SketchUp 27.0.300 (macOS, Ruby 3.4.9) and live METr v.1.98/2.75 with synthetic mixed-use fixtures built through `tools/hostkit/mixed_use_fixture.rb` and `tools/hostkit/opaque_elements_check.rb`. Raw models, exports and captures were not kept.

## Build provenance

- `OE05` (and initial runs of `OE01`–`OE04`) ran on `main` commit `2f9a456cf788` (`build 21a5179dc98c`, RBZ SHA-256 `b739da4dc7f19bbc55898dde5a0c8956bf28eb4c9b42d9c8d224aad70e9045a2`).
- `OE04` Run 1 caught [#1122](https://github.com/ph-composer/ph-composer-skp/issues/1122): rewriting a Window `ComponentDefinition`'s pane material in place with unchanged bounds and undoing that change left SketchUp 27.0.300 displaying stale pane materials until `active_view.refresh` ran. [PR #1123](https://github.com/ph-composer/ph-composer-skp/pull/1123) added `Windows::Units::ViewRefresh` (`b6751238d936`, squash-merged to `main` as `0c75b6c5b38e`, `build a0ca6364f21c`).
- `OE04` Run 2 passed on branch commit `b6751238d936` (`build a0ca6364f21c`, identical shipped sources to merged `0c75b6c5b38e`).
- `OE01`, `OE02` and `OE03` were re-run on merged `main` `0c75b6c5b38e` (`build a0ca6364f21c`, RBZ SHA-256 `f3882007db7542743567b79dece1e418cead28624e4ee5708c89df47ec3c69fe`), so all five recorded ledger rows (`OE01`–`OE05`) match current `main` with zero stale dependencies.

## Results summary

| Case | Control | Build / commit | Result |
| --- | --- | --- | --- |
| `OE01` | Bridge | `a0ca6364f21c` / `0c75b6c5b38e` | Pass (3/3 assertions) |
| `OE02` | Bridge + Codex CU (`gpt-6.3-astra`, `@oai/sky`) | `a0ca6364f21c` / `0c75b6c5b38e` | Pass (3/3 assertions) |
| `OE03` | Bridge + Codex CU (`gpt-6.3-astra`, `@oai/sky`) + CGEvent Option tap | `a0ca6364f21c` / `0c75b6c5b38e` | Pass (3/3 assertions) |
| `OE04` Run 1 | Bridge + Codex CU (`gpt-6.3-astra`, `@oai/sky`) | `21a5179dc98c` / `2f9a456cf788` | Fail (stale viewport pixels until `view.refresh`; filed #1122) |
| `OE04` Run 2 | Bridge + Codex CU (`gpt-6.3-astra`, `@oai/sky`) | `a0ca6364f21c` / `b6751238d936` (PR #1123) | Pass (3/3 assertions; zero manual view refresh) |
| `OE05` | Bridge + live METr v.1.98/2.75 (`PHX/scripts/metr/metr_web.py`) | `21a5179dc98c` / `2f9a456cf788` | Pass (2/2 assertions; 0 errors in METr) |

## OE01: bridge placement, geometry, areas, preflight, switch and Undo

Ran `PhComposerOpaqueElementsCheck.setup` on the synthetic mixed-use fixture (`Retail Shop` east wall at `x = 6 m`, north wall at `y = 6 m`).

- **Geometry and thermal reads**: `Synthetic entry` (`1.0 m` rated `opaque_door` at `U = 1.2` + `0.5 m` glazed sidelight, height `2.1 m`, sill `y = 0.0 m`) drew `["PhComposer_Window_Opaque", "PhComposer_Window_Glass"]` (one Face per element) with `uw_w_m2k: 0.8790`, `u_opaque_w_m2k: 1.2`, `u_opaque_effective_w_m2k: 1.2781`, `opaque_area_m2: 2.1`. `Synthetic sleeve` (`1.0 × 0.5 m` `through_wall_equipment` at `U = 2.839`, 3 copies at `y = 0.5 m`) drew `["PhComposer_Window_Opaque"]` with `uw_w_m2k: null`, `u_opaque_w_m2k: 2.839`, `u_opaque_effective_w_m2k: 3.079`, `opaque_area_m2: 0.5`.
- **Wall cuts, areas and preflight**: Retail Shop east wall read gross `18.0 m²`, glazed `1.05 m²`, opaque elements `2.1 m²`, net opaque `14.85 m²` (SketchUp native Face area `14.85 m²`). North wall read gross `18.0 m²`, glazed `0 m²`, opaque elements `1.5 m²`, net opaque `16.5 m²` (native Face area `16.5 m²`). `unit_findings` was empty and `export_preflight` reported `0` blocking findings.
- **Switch and Undo**: Switching the door element to `through_wall_equipment` updated `u_opaque_w_m2k` to `2.839` (`u_opaque_effective_w_m2k: 2.9171`) and redrew the definition; switching back to `opaque_door` restored `1.2` (`1.2781`). One `Sketchup.undo` returned the door element to `through_wall_equipment` (`u_opaque_w_m2k: 2.839`, preserving `rated_u_w_m2k: 1.2`).

## OE02: panel create rated door Type, place on floor line, Undo and Redo

- Created `Panel door` (`1.0 × 2.1 m`) in Window Types, set **Export as** to `Opaque door`, **U-value** to `Rated`, and entered `1.2 W/(m²·K)`. Bridge readback confirmed `export_as: "opaque_door"`, `u_source: "rated"`, `rated_u_w_m2k: 1.2`, `uw_w_m2k: null`, `u_opaque_w_m2k: 1.2`, `u_opaque_effective_w_m2k: 1.3181`, `opaque_area_m2: 2.1`, `findings: []`.
- Clicked **Place**, typed `0` + Return to lock sill to `0.0 m`, and clicked Retail Shop's east wall. Placed solid opaque door Unit `wun_cf2e6baa8a4b` (`entity_path [48881, 48883, 49057]`) on `fac_59c0cc67c08d` at `y_m = 0.0`, reducing east wall net opaque and native Face area from `18.0` to `15.9 m²` (`opaque_element_area_m2: 2.1`, `0` blockers).
- One native `Cmd+Z` removed only `wun_cf2e6baa8a4b` (Units `3 -> 2`, east opaque elements `2.1 -> 0 m²`, native Face `15.9 -> 18.0 m²`). One native `Cmd+Shift+Z` restored `wun_cf2e6baa8a4b` with the same `unit_id` and `entity_path` at `y_m = 0.0`.

## OE03: native Move + Option Copy array, unique IDs and Type U-value propagation

- Placed one `Synthetic sleeve` (`wnt_cb4ec72614f2`, `1.0 × 0.5 m`, `through_wall_equipment`, `U = 2.839`) at `0.5 m` sill on Retail Shop's north wall (`fac_fcac1d71c170`).
- Entered `Building > Retail Shop`, selected the sole sleeve instance, activated SketchUp's native `MoveTool` (`m`), toggled Copy mode with a real macOS `CGEvent` Option tap (`keyCode 58`), moved `1.5 m` along the wall and typed `*2` + Return. Before any Windows action, all three glued instances (`49057`, `49061`, `49062` at `X = 5.5, 4.0, 2.5 m`) carried the copied `unit_id` `wun_ad3248d4d83f` and `units.all` reported `window.copy_id_pending` on all three.
- In Window Types, edited `Synthetic sleeve`'s rated U-value from `2.839` to `3.5 W/(m²·K)` and committed with Return. That Windows action retained `wun_ad3248d4d83f` on `49057` and assigned `wun_08150f0e919e` (`49061`) and `wun_bd37c5050177` (`49062`) to the two copies (raw instance dictionaries matched `units.all` with `findings: []`). Both `equipment_u_w_m2k` and `u_opaque_w_m2k` read `3.5`, all three export Door rows carried `u_w_m2k: 3.5`, north wall read `3` Units / `1.5 m²` opaque elements / `16.5 m²` net opaque (matching native Face area `16.5 m²`), and `export_preflight` reported `0` blockers.

## OE04: switch placed Type from Window to Opaque door, redraw solid, totals and Undo

- **Run 1 (`2f9a456cf788`, fail)**: Switching a two-Unit placed glazed Type (`Switch pair 1.2x1.8`) to `Opaque door` updated `definition.entities` to `PhComposer_Window_Opaque` immediately, but SketchUp 27.0.300 kept rendering blue glass even after `active_view.invalidate`, and did the same in reverse after `Cmd+Z`, until `active_view.refresh` ran. Filed [#1122](https://github.com/ph-composer/ph-composer-skp/issues/1122) and merged [PR #1123](https://github.com/ph-composer/ph-composer-skp/pull/1123).
- **Run 2 (`b6751238d936`, build `a0ca6364f21c`, pass)**: Placed two glazed Units of `Switch pair 1.2x1.8` (`Synthetic panel g0` with `Ug = 0.6`, `g = 0.0` and `Synthetic frame`) on Retail Shop's east wall (`x = 1.0, 3.5 m`, `y = 0.5 m`). Switching **Export as** to `Opaque door` in Window Types updated the canvas to solid `OPAQUE`, replaced `Uw`/`Uw,installed` with `Uopaque 0.759` and `Uopaque,installed 0.87 W/(m²·K)` with zero warnings, moved `4.32 m²` on the east wall from glazed to opaque elements (`net_opaque_area_m2: 13.68 m²`), and automatically repainted both Units solid brown-grey in the viewport with zero manual view refresh. One native `Cmd+Z` automatically repainted both Units back to translucent blue glass with zero manual refresh and restored `Window`, `Uw 0.759`, `PhComposer_Window_Glass`, and exact baseline Unit/wall readbacks.

## OE05: live METr v.1.98/2.75 import and opaque-vs-window demand comparison

Exported the `OE01` Model from SketchUp 27.0.300 (`oe05-opaque.metr.json`, `0` export findings), then changed only `Synthetic entry`'s door element (`1.0 × 2.1 m`) to `Window` using a `g = 0.0` panel (`Ug = 1.2`) and frame (`Uf = 1.2`, `psi_g = 0.0`) giving identical `Uw = 1.2 W/(m²·K)` and `u_effective = 1.2781 W/(m²·K)`, and exported `oe05-window.metr.json` (`0` export findings). Loaded and calculated both files in live METr v.1.98/2.75 via `PHX/scripts/metr/metr_web.py` (`0` errors in all cases).

In METr's loaded `Retail` `projectJSON` for `oe05-opaque.metr.json`:

- `WALL [Opaque element, U 1.2 W/m2K, Wall]`: `eDoorC = true` (Exterior door ticked), `areaC = 2.1 m²`, `U = 1.2`.
- `WALL [Opaque element, U 2.839 W/m2K, Wall]`: `eDoorC = false` (Exterior door not ticked), `areaC = 1.5 m²`, `U = 2.839`.
- `WALL [Exterior Wall 300mm]`: `areaC = 64.35 m²` (`72.0` gross minus `3.0` south window, `1.05` sidelight, `2.1` door and `1.5` sleeves; total wall area conserved).
- `building.lZone[0].lTbZ` held four grouped Ambient (`typeTbZ = -15`) installation thermal bridge rows at `psiTbZ = 0.04`:
  - `Synthetic entry: Model default, 1.000 m` (`lengthTbZ = 2.0 m`, top + bottom)
  - `Synthetic entry: Model default, 2.100 m` (`lengthTbZ = 2.1 m`, outer jamb; shared edge with sidelight omitted)
  - `Synthetic sleeve: Model default, 0.500 m` (`lengthTbZ = 3.0 m`, 3 sleeves × 2 sides)
  - `Synthetic sleeve: Model default, 1.000 m` (`lengthTbZ = 6.0 m`, 3 sleeves × 2 sides)

In `oe05-window.metr.json`, `Retail` kept net wall area `64.35 m²`, moved the `2.1 m²` door to a window component (`eDoorC = false`, METr computed `U = 1.2866`), and dropped the two door rows from `lTbZ` (keeping the two sleeve rows).

| Metric (`Retail` case, live METr) | Opaque door | `g = 0` Window door | Difference (Opaque − Window) |
| --- | ---: | ---: | ---: |
| Heating demand [kWh/m²yr] (IP [kBtu/ft²yr]) | `19.7678` (`6.27`) | `19.6618` (`6.23`) | `+0.1060` (`+0.54%`) |
| Cooling demand [kWh/m²yr] (IP [kBtu/ft²yr]) | `47.8673` (`15.17`) | `47.4215` (`15.03`) | `+0.4458` (`+0.94%`) |
| Heating load [W/m²] (IP [Btu/hr·ft²]) | `27.4839` (`8.71`) | `27.4839` (`8.71`) | `0.0000` (`0.00%`) |
| Cooling load [W/m²] (IP [Btu/hr·ft²]) | `24.6797` (`7.82`) | `24.4517` (`7.75`) | `+0.2280` (`+0.93%`) |
| Site energy [kWh/m²yr] (IP [kBtu/ft²yr]) | `102.7547` (`32.57`) | `102.5484` (`32.51`) | `+0.2063` (`+0.20%`) |
| Source energy [kWh/m²yr] (IP [kBtu/ft²yr]) | `206.9479` (`65.60`) | `206.5326` (`65.47`) | `+0.4153` (`+0.20%`) |

`Apartments` (unchanged control case) was identical across all six metrics (`Heating demand 15.5837`, `Cooling demand 50.9687`, `Heating load 27.0523`, `Cooling load 25.0288`, `Site energy 197.702`, `Source energy 3147`).

## End-of-sitting package verification

After [PR #1123](https://github.com/ph-composer/ph-composer-skp/pull/1123) merged to `main` (`0c75b6c5b38e`), `make install SKETCHUP_VERSION=2027` built and installed `dist/ph_composer.rbz` (`build a0ca6364f21c`, RBZ SHA-256 `f3882007db7542743567b79dece1e418cead28624e4ee5708c89df47ec3c69fe`):

- **Installed-files comparison**: `acceptance_run.py package` matched all `1,100` entries against SketchUp 2027 Plugins with `0` mismatches and `0` extras.
- **Fresh-process readback**: A fresh SketchUp 27.0.300 process (PID `80821`, differing from prior PID `75462`) loaded `extension.loaded: true`, `version: 0.2.0a6`, `build: a0ca6364f21c`, `commit: 0c75b6c5b38e`, passed the `OE01` rerun, and quit cleanly.

# Mixed-use two-Segment model in SketchUp 2026, METr and WUFI-Passive (`MU01`)

On 2026-12-20, acceptance case `MU01` for [issue #768](https://github.com/ph-composer/ph-composer-skp/issues/768) passed all four assertions on SketchUp 26.1.188 (macOS, Ruby 3.2.2) and live METr v.1.98/2.75 (`metr.c3rro.com`) using the synthetic overhanging mixed-use fixture (`tools/hostkit/mixed_use_fixture.rb`), and both exported WUFI-Passive XML files opened and calculated with `0` errors and `0` manual edits in Windows `WUFI® Passive V.3.6.0.1` (Parallels `Windows 11`). Raw models, screenshots, exports, WUFI XML files and logs remain local outside the repository under gitignored `_private/host/issue-768-2026-12-20/MU01/`.

## Build provenance

- Ran on `main` commit `59d1172d080bd748e6cfb41d21803a8fda74d567` (`build 73b69a3f4820`, API `1.183`, `PHX 1.61.31`, `honeybee-ph 1.33.92`, Stage `768-01` merged in [PR #932](https://github.com/ph-composer/ph-composer-skp/pull/932)).
- Packaged RBZ (`dist/ph_composer.rbz`, `1,047` files, `10,203,032` bytes, `30,554,948` bytes installed, SHA-256 `966aef4ecd480d6a2d0bb2268596c0bf7c6d933c6c564da84961e070ab67203c`) matched installed Plugins (`commit_matches_head: true`, `dirty: false`, `0` mismatches, `0` extras).
- Fixture `mixed-use.skp` (`183,379` bytes, SHA-256 `8102c696fefd57b038417f3c8c77b7542d944b0970d3a8618aaf5ab79ac4482b`) was built fresh from `_private/host/blank-template.skp` (template scale figure `Sree` erased), saved, quit cleanly, and reopened in a fresh SketchUp 26.1.188 process (`pid 15692`).

## Synthetic overhanging fixture (`MU01`)

- `Retail` (`6 x 6 x 3 m`, ground floor, non-residential `Phius 2024 CORE`, `office_administrative`, `1` floor): `Retail Program` (`0.20` people/m², `8.0 W/m²` lighting, `5.0 W/m²` electric equipment, weekday 8:00 to 18:00 schedule), `q50 = 0.6 m³/(h m²)`, `several_sides_high_screening`, `Slab on grade` foundation interface (blank values from Model), south window `Retail South 2x1.5` (`2.0 x 1.5 m`).
- `Apartments` (`6 x 8 x 3 m`, upper storey cantilevered `2.0 m` south over `Retail`, residential `Phius 2024 CORE`, `1` floor): two Zones/Dwellings (`Apt 1`, `1` bedroom / `2` occupants; `Apt 2`, `2` bedrooms / `3` occupants), automatic multifamily lighting and plug-load method, `n50 = 1.0 1/h`, `several_sides_moderate_screening`, no Ground faces or foundation interfaces, south window `Apt South 1.5x1.5` (`1.5 x 1.5 m`).
- Shared boundary: `36.00 m²` paired `Surface` floor/ceiling (`Interior Separation 250mm`, two Face pairs), plus intra-Segment party wall between `Apt 1` and `Apt 2` (`Interior Party Wall 250mm`, dropped on export).
- Separate mechanical systems per Segment (`Apartments`: `Apt ERV`, `Apt HP-1` / `Apt HP-1.1`, `Apt DHW` / `Apt H-1`; `Retail`: `Retail ERV`, `Retail HP-1` / `Retail HP-1.1`, `Retail DHW` / `Retail H-1`), complete synthetic Site/Climate (`40.78, -73.97`, design temps `-10.0 / 35.0 C`), entered performance limits (`Apartments`: `18/12/15/9`, `4200 kWh/person`; `Retail`: `22/14/18/11`, `115 kWh/m²`).
- Preflight on build reported `blocking_count: 0`, `findings_count: 0`.

## SketchUp 26.1.188 checks

Executed via host bridge and Codex computer-use (`gpt-6.3-astra`, `node_repl` + `@oai/sky`). All 5 normalized `1080 x 780` PNG screenshots (`01-panel-both-certified.png`, `02a-retail-settings-open.png`, `02-panel-retail-not-certified.png`, `03-panel-after-undo.png`, `04-panel-after-redo.png`) were inspected directly before recording pass.

- **Export #1 (`both-certified.*`)**: Started via `PhComposerMixedUseFixture.start_metr_export!` and verified via `host_bridge.py wait-for export_finished` (`met: true`, `stage: finished`, `status: completed`).
- **Default panel state**: Zones > Geometry listed `Apartments` (`Default`, `228 m²`) and `Retail` (`144 m²`) with no `Not certified` tag. Opening `Retail` Building Segment settings showed **Single dwelling** disabled (because **Building category** was `Non-residential`) and **Included in Passive House certification** checked.
- **Uncheck, Save, Undo and Redo**: Unchecking **Included in Passive House certification** on `Retail` and clicking **Save** displayed `Retail settings saved.` and the `Not certified` tag on `Retail`. Focusing `mixed-use.skp` and sending `Cmd+Z` removed the tag on the first attempt; sending `Cmd+Shift+Z` restored it.
- **Bridge readback**: Confirmed `Retail` (`bsg_0a3e2cd7a914`) `certified: false`, `stored: true`, `extension_status: "understood"`, `revision: 4`.
- **Export #2 (`retail-uncertified.*`)**: Verified via `host_bridge.py wait-for export_finished` (`met: true`, `stage: finished`, `status: completed`).
- **Clean quit**: Quit SketchUp via `host_bridge.py quit` (`closed 1 documents`) without saving over `mixed-use.skp`. No SketchUp process remained running, and `~/Library/Logs/DiagnosticReports/` showed zero new SketchUp reports.

## Exported artifact and offline WUFI XML checks

Offline WUFI-Passive XML files were generated from the exported HBJSON files with `PHX.to_WUFI_XML` (`PHX 1.61.31`).

| Artifact set | Bytes (`hbjson` / `metr.json` / `report.html` / `xml`) | `orphaned_shades` | HBJSON `is_certified` | Shared `36.00 m²` exposure (METr & XML) | `tightEnv50` (Apartments / Retail) | HTML Export report row |
| --- | --- | ---: | --- | --- | --- | --- |
| `both-certified` | `101,448` / `174,676` / `151,406` / `90,605` | `0` | `Apartments: True`, `Retail: True` | `(1, 1)` in both Variants | `0.713556` / `0.600000` | `Apartments / Retail`, `2`, `36.00`, `Zone 1 (code 1)`, `Excluded` |
| `retail-uncertified` | `101,449` / `174,678` / `151,458` / `90,607` | `0` | `Apartments: True`, `Retail: False` | `(1, -3)` in both Variants | `0.570844` / `0.600000` | `Apartments / Retail (not certified)`, `2`, `36.00`, `Space with the same inner conditions (code -3)`, `Included` |

Additional verified values from `both-certified`:

- Both HTML Export reports read `Converted by PHX 1.61.31, honeybee-ph 1.33.92.` and include **Shading between Building Segments** with `Apartments Shading` and `Retail Shading`.
- `Apartments`: `bCatResnR = 1`, `certCri = 9` (WUFI XML `PH_CertificateCriteria = 7`, Phius 2021 CORE fallback), `nUnits = 2`, `loadsZ.nOcc = 5`, `lHomeDev = 8` (multifamily devices), `lProces = []`, `lFoundPH = 0`, `Retail Shading` (`-1, -1, -1`, `72.0 m²`), `cliLoc` limits `(18.0, 12.0, 15.0, 9.0, pEud[5]=2.014)`, devices `['Apt ERV', 'Apt H-1', 'Heat pumps: Apartments']`, `dehumC = True`, `dcopC = 1.2`.
- `Retail`: `bCatResnR = 2`, `certCri = 9` (WUFI XML `PH_CertificateCriteria = 7`), `nUnits = 1`, `loadsZ.nOcc = 2`, `lPersZ[0].nOcc = 7.2`, `lHomeDev = []`, `lProces[0].totEnUse = 468.0` (`5.00 W/m2 x 36.0 m2 x 2600 full-load h`), `lFoundPH = 1` (`Slab on grade`, `36.0 m²`), `Apartments Shading` (`-1, -1, -1`, `144.0 m²`), `cliLoc` limits `(22.0, 14.0, 18.0, 11.0, pEud[5]=2.014)`, devices `['Heat pumps: Retail', 'Retail ERV', 'Retail H-1']`, `dehumC = True`, `dcopC = 1.2`.

## Live METr v.1.98/2.75 consumer checks

Executed via Codex computer-use (`gpt-6.3-astra`, `node_repl` + `@oai/sky`) in Vivaldi at `metr.c3rro.com` (IP units). Both files were loaded via `Project > Locally > Load` with **Store & Sync in the cloud** unchecked and zero manual model edits. No authentication or anti-bot gate appeared, no project was saved or synced, and only the temporary METr tab(s) were closed. All 11 normalized `2992 x 1876` PNG screenshots (`05a`, `05b`, `06a` through `06e`, `07a` through `07d`) were inspected directly before recording pass.

| Metric | Load A `Apartments` | Load A `Retail` | Load B `Apartments` | Load B `Retail` |
| --- | ---: | ---: | ---: | ---: |
| Status | `PH case: 1, OK/Warning(s)` | `PH case: 1, OK/Warning(s)` | `PH case: 1, OK/Warning(s)` | `PH case: 1, OK/Warning(s)` |
| Errors / Warnings | `0` / `6` | `0` / `6` | `0` / `6` | `0` / `6` |
| Program / Category | `PHIUS CORE 2024` / Residential | `PHIUS CORE 2024` / Non-residential | `PHIUS CORE 2024` / Residential | `PHIUS CORE 2024` / Non-residential |
| Units / Occupants | `2` / `5` | `1` / `2` | `2` / `5` | `1` / `2` |
| Shared separation outer side | `Zone 1: Apartments` | `Zone 1: Retail` | `Space with the same conditions` | `Space with the same conditions` |
| Component to conditioned space [ft²] | not listed | not listed | `387.5` | `387.5` |
| `All components` [ft²] | `1550.0` | `1162.5` | `1937.5` | `1550.0` |
| `q50` [cfm/ft²] | `0.039` | `0.0328` | `0.0312` | `0.0328` |
| Remaining elements | `C.1: Retail Shading` | `C.1: Apartments Shading` | `C.1: Retail Shading` | `C.1: Apartments Shading` |
| Foundation interfaces | `0` | `1` (`Slab on grade`, `387.501 ft²`) | `0` | `1` (`Slab on grade`) |
| Heating demand [kBtu/ft²yr] | `4.94` | `2.43` | `4.94` | `2.56` |
| Cooling demand [kBtu/ft²yr] | `16.16` | `15.58` | `16.16` | `15.47` |
| Heating load [Btu/hr ft²] | `8.58` | `6.16` | `8.71` | `6.6` |
| Cooling load [Btu/hr ft²] | `7.93` | `6.45` | `8.07` | `6.66` |
| Site energy [kBtu/ft²yr] | `62.67` | `31.55` | `62.67` | `31.54` |
| Source energy | `3147 kWh/Person yr` | `63.55 kBtu/ft²yr` | `3147 kWh/Person yr` | `63.53 kBtu/ft²yr` |

Load A `Retail` monthly shading factors for `C.4: Retail South 2x1.5 / Element` (arithmetic mean `0.4748`, all 12 months below `1.0` under the cantilevered `Apartments Shading`):

| Jan | Feb | Mar | Apr | May | Jun | Jul | Aug | Sep | Oct | Nov | Dec |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `0.792` | `0.589` | `0.378` | `0.289` | `0.316` | `0.347` | `0.332` | `0.288` | `0.31` | `0.488` | `0.731` | `0.838` |

Notes from live METr:

- Switching from Load A to Load B added `387.5 ft²` (`36.00 m²` rounded to one decimal place) to both `Apartments` (`1550.0` to `1937.5 ft²`) and `Retail` (`1162.5` to `1550.0 ft²`), and dropped `Apartments` `q50` by `20%` (`0.039` to `0.0312 cfm/ft²`) while `Retail` stayed at `0.0328 cfm/ft²`.
- All four cases initially showed METr's standard geometry-shading consistency prompt until running **Calculate mean month shading**, after which all four calculated with `0` errors and `0` manual edits.
- In IP mode, METr's Process loads table labels `Total energy use` as `[kBtu/yr]` while showing the raw `468` value from `lProces[0].totEnUse` (`kWh/yr`); upstream PHX notes confirm METr computes process loads in `kWh/yr` and only mislabels the IP display column.
- Remaining warnings (`6` per case) were expected from the synthetic fixture (targets above baseline, missing ventilation ducts, unadjusted ERV flow for `Apartments` occupants, supportive device energy check, and METr's residential-only note on the default DHW piping calculator for `Retail`).

## Live WUFI-Passive V.3.6.0.1 desktop consumer checks

Executed on 2026-12-20 in Parallels `Windows 11` running `WUFI® Passive V.3.6.0.1` (`WUFIplus.exe`, IP units), driven via `prlctl exec` and inspected via full-resolution `4096 x 2076` `prlctl capture` PNGs (`08a` through `08f`, `09-tree-retail`, `09a` through `09k`, `10-b-ph-scope`, and `10a` through `10h`). Both XML files (`both-certified.xml` as Load A and `retail-uncertified.xml` as Load B) were opened directly, accepted the SI-to-IP conversion prompt (`Yes`), and switched `Scope` from `WUFI Plus` to `Passive house verification` (`English/IP/Outer dimensions/Phius CORE 2021`). All four Variants ran **Calculate WUFI shading** with `0` errors and `0` manual edits. Switching from Load A to Load B answered **No** to the save prompt, and no `.mwp`, `.wlp` or `.xml` file was saved or overwritten. WUFI-Passive and Parallels were left running cleanly.

| Metric | Load A `Apartments` | Load A `Retail` | Load B `Apartments` | Load B `Retail` |
| --- | ---: | ---: | ---: | ---: |
| Errors / Warnings | `0` / `6` | `0` / `8` | `0` / `6` | `0` / `8` |
| Certificate criteria | `Phius CORE 2021` | `Phius CORE 2021` | `Phius CORE 2021` | `Phius CORE 2021` |
| Category / Occupancy | Residential / Residential | Non-residential / Office/Administrative building | Residential / Residential | Non-residential / Office/Administrative building |
| Units / Occupants / Floors | `2` / `5` / `1` | `1` / `2` / `1` | `2` / `5` / `1` | `1` / `2` / `1` |
| Shared separation outer side | `Zone 1: Apartments` | `Zone 1: Retail` | `Space with the same inner conditions` | `Space with the same inner conditions` |
| Envelope area (interior excluded) [ft²] | `1550` | `1162.5` | `1937.5` | `1550` |
| `q50` [cfm/ft²] | `0.039` | `0.0328` | `0.0312` | `0.0328` |
| Remaining elements | `Component 1: Retail Shading` | `Component 1: Apartments Shading` | `Component 1: Retail Shading` | `Component 1: Apartments Shading` |
| Foundation interfaces | `0` | `1` (`Slab on grade`, `387.5008 ft²`, `U=0.023`, `P=78.7402 ft`) | `0` | `1` (`Slab on grade`, unchanged in XML) |
| Heating demand [kBtu/ft²yr] | `4.94` | `2.43` | `4.94` | `2.56` |
| Cooling demand [kBtu/ft²yr] | `16.15` | `15.58` | `16.15` | `15.47` |
| Heating load [Btu/hr ft²] | `8.57` | `6.16` | `8.71` | `6.59` |
| Cooling load [Btu/hr ft²] | `7.97` | `6.47` | `8.1` | `6.68` |
| Site energy [kBtu/ft²yr] | `62.67` | `31.55` | `62.67` | `31.55` |
| Source energy | `3,147 kWh/Person yr` | `63.55 kBtu/ft²yr` | `3,147 kWh/Person yr` | `63.53 kBtu/ft²yr` |

Load A `Retail` monthly shading factors for `South (A180°, 32.29 ft²)` under `Apartments Shading` (arithmetic mean `0.4758`, within `0.002` of METr in every month):

| Jan | Feb | Mar | Apr | May | Jun | Jul | Aug | Sep | Oct | Nov | Dec |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `0.793` | `0.59` | `0.38` | `0.29` | `0.317` | `0.348` | `0.333` | `0.289` | `0.311` | `0.489` | `0.732` | `0.838` |

Notes from live WUFI-Passive V.3.6.0.1:

- Switching from Load A to Load B added `387.5 ft²` (`36.00 m²`) to both `Apartments` (`1550` to `1937.5 ft²`) and `Retail` (`1162.5` to `1550 ft²`), and dropped `Apartments` `q50` by `20%` (`0.039` to `0.0312 cfm/ft²`) while `Retail` stayed at `0.0328 cfm/ft²`.
- Calculated heating demand, cooling demand, heating load, cooling load, site energy and source energy match live METr v.1.98/2.75 within `0.00` to `0.04` across all four cases.
- In IP mode, WUFI-Passive desktop labels the Process loads column `Total energy use [kWh/yr]` and shows `468` for `Retail Shop: Electric Equipment`, confirming that METr's `[kBtu/yr]` IP column header is a display-label bug only.
- On `Case 2: Retail`, `PH case > General` showed `Non-residential`, `Office/Administrative building`, `1` unit, `2` occupants, `1` floor, internal heat gains `3.088 Btu/hr ft²` and floor area `313.8756 ft²`; `Case 1: Apartments` showed `Residential`, `2` units, `5` occupants, `1` floor, internal heat gains `2.88 Btu/hr ft²` and floor area `425.3897 ft²`. (`PH case > General` and `Foundation interface` tabs were directly inspected on Load A and unchanged in Load B XML.)
- On `Case 1: Apartments` (which has `0` `FoundationInterface` entries), clicking the `Foundation interface` tab in `WUFI® Passive V.3.6.0.1` raised a WinForms unhandled exception dialog (`Index was out of range. Must be non-negative and less than the size of the collection. Parameter name: index.`). Clicking `Continue` dismissed it cleanly with no calculation impact; that tab was not opened on File B.
- `Case 2: Retail` showed `8` warnings in WUFI-Passive (versus `6` in METr) due to two `Failed to calculate Number of Bedrooms per Unit, NBr= 0 < NUnits= 1` lines, target comparisons under the `Phius CORE 2021` XML fallback (including `primary energy ... above the target value 24.5 kBtu/ft²yr`), missing ventilation ducts, and the residential-only DHW piping calculator note. `Case 1: Apartments` matched METr with `6` warnings.
- Window `Retail South 2x1.5 / Element` (`32.29 ft²`, `S (100 %)`) imported with `Uw -mounted = 0.1459 Btu/hr ft² °F`, frame factor `0.8219`, `U-value frame = 0.2037 Btu/hr ft² °F`, psi-values `0.0231 Btu/hr ft °F` on all four sides, reveal depth `3.937 in`, and edge-of-glazing distance `3.1496 in`.

Issue #768 is complete and ready to close.

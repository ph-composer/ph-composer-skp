# Inter-Segment shading in SketchUp 2026 and METr

On 2026-12-20, [issue #767](https://github.com/ph-composer/ph-composer-skp/issues/767) passed closing acceptance on SketchUp 26.1.188 (macOS, Ruby 3.2.2) and live METr v.1.98/2.75 (`metr.c3rro.com`) with synthetic fixtures. This is a host and consumer verification summary with no `cases.json` ledger row. Raw models, screenshots, exports and logs remain local outside the repository under gitignored `_private/host/issue-767-2026-12-20/`.

## Build provenance

- Both exports ran on `main` commit `b61a8fd4c5b2b8bd85173a42eeb24aa97e475ea0` (`build cc95d9038d48`, API `1.183`, `PHX 1.61.31` via [PH-Tools/PHX#254](https://github.com/PH-Tools/PHX/pull/254), `honeybee-ph 1.33.92`, implementation merged in [PR #930](https://github.com/ph-composer/ph-composer-skp/pull/930)).
- Packaged RBZ (`dist/ph_composer.rbz`, `1,047` files, `10,202,893` bytes, `30,554,579` bytes installed, SHA-256 `8b86d0fd4e8c54fcf36479284ef21a9328b50b48dd75aa2fa7b9c29d69fca783`) matched installed Plugins (`commit_matches_head: true`, `dirty: false`).

## Synthetic fixtures

- **Two-Segment overhanging model** (`two-segment.skp`):
  - `Retail` (`x = 0..6, y = 0..6, z = 0..3`): `Ground` floor (`36.00 m²`), four `Outdoors` walls (`18.00 m²` each), shared `Surface` ceiling (`36.00 m²`), one hosted south-facing Window (`Retail South 2x1.5`, `2.0 x 1.5 m`, sill `0.8 m` at `y = 0, x = 2..4, z = 0.8..2.3`), `Space Retail` (`29.16 m²`, `72.90 m³`), `q50 = 0.6 m³/(h m²)`, `several_sides_high_screening`.
  - `House` (`x = 0..6, y = -3..6, z = 3..6`, cantilevered `3.0 m` south over `Retail`'s south wall and Window): Solve adjacency split `House`'s floor into `36.00 m²` shared `Surface` and `18.00 m²` `Outdoors` cantilevered soffit (`y = -3..0, z = 3.0`), plus four `Outdoors` walls (`18.00 m²` south/north, `27.00 m²` east/west) and `Outdoors` roof (`54.00 m²`), `Space House` (`45.36 m²`, `113.40 m³`), `n50 = 2.0 1/h`, `one_side_moderate_screening`, no Windows.
  - Shared `Synthetic Wall 300mm`, `Synthetic ERV` serving both Zones, synthetic Site/Climate (`40.78, -73.97`).
- **One-Segment control model** (`one-segment.skp`): `Retail` alone with the same south Window, Space, ERV, airtightness, and Climate (`Outdoors` roof in place of shared ceiling).

## SketchUp 26.1.188 checks

Executed via host bridge on SketchUp 26.1.188 (Ruby 3.2.2, `ph_composer 0.2.0a5`).

- **Two-Segment preflight and export**: Solve produced `1` `Ground` floor, `1` `Outdoors` cantilevered soffit, `8` `Outdoors` walls, `1` `Outdoors` roof, and `2` shared `Surface` faces. Preflight reported `16` findings (`0` blocking). Export completed (`export.complete`).
- **One-Segment control preflight and export**: Preflight reported `8` findings (`0` blocking). Export completed (`export.complete`).

## Exported artifact checks

| Artifact set | Bytes (`hbjson` / `metr.json` / `report.html`) | HBJSON `orphaned_shades` | METr shading components (`idIC`, `idEC`, `idAssC`) | METr `tightEnv50` (House / Retail) | HTML Export report |
| --- | --- | ---: | --- | --- | --- |
| `two-segment` | `76,788` / `134,872` / `119,290` | `0` | `House`: `Retail Shading` (`-1, -1, -1`), `4` polys, `72.00 m²`; `Retail`: `House Shading` (`-1, -1, -1`), `6` polys, `162.00 m²` | `1.40` / `0.60` | `Converted by PHX 1.61.31, honeybee-ph 1.33.92.`; table lists `House <- Retail` (`4`, `72.00`) and `Retail <- House` (`6`, `162.00`) |
| `one-segment` | `49,377` / `64,035` / `77,685` | `0` | none (`0` shading components) | n/a / `0.60` | `Converted by PHX 1.61.31, honeybee-ph 1.33.92.`; no **Shading between Building Segments** table |

Verified polygon details in `two-segment.metr.json`:

- `Retail`'s `House Shading` (`162.00 m²`, 6 polygons) includes the `18.00 m²` cantilevered south soffit (`y = -3..0, z = 3.0, nVec = [0, 0, -1]`), `54.00 m²` roof, `18.00 m²` north and south walls, and `27.00 m²` east and west walls; it excludes the `36.00 m²` shared `Surface` floor and all of `Retail`'s own Faces.
- `House`'s `Retail Shading` (`72.00 m²`, 4 polygons) contains `Retail`'s four `18.00 m²` exterior walls with unpunched geometry (`idPolyI: []` across the `3.00 m²` south Window); it excludes `Retail`'s `36.00 m²` `Ground` floor, `36.00 m²` shared `Surface` ceiling, and all of `House`'s own Faces.
- Envelope areas and `tightEnv50` exclude shade components: `House` `tightEnv50` equals `2.0 * 113.4 / 162.0 = 1.4000000000000004 m³/(h m²)`, and `Retail` stays `0.6 m³/(h m²)`.
- For Load B control in METr, a copy `two_segment_no_house_shading.metr.json` (`128,385` bytes) removed `House Shading` and its 6 unshared polygons from `Retail` (0 polygon overlap with remaining components).

## Live METr v.1.98/2.75 consumer checks

Executed via Codex computer-use (`gpt-6.3-astra`, `node_repl` + `@oai/sky`) in Vivaldi at `metr.c3rro.com` (IP units). Both files were loaded locally (`Project > Locally > Load`) with **Store & Sync in the cloud** unchecked throughout. No authentication or anti-bot gate appeared, and no project was saved or synced. All 15 normalized PNG screenshots were inspected directly before recording pass.

| Metric | Load A `Retail` (with `House Shading`) | Load A `House` (with `Retail Shading`) | Load B `Retail` (control, no `House Shading`) |
| --- | ---: | ---: | ---: |
| Status | `PH case: 1, OK/Warning(s)` | `PH case: 1, OK/Warning(s)` | `PH case: 1, OK/Warning(s)` |
| Errors / Warnings | `0` / `12` | `0` / `14` | `0` / `12` |
| Shading under Remaining elements | `C.1: House Shading` | `C.1: Retail Shading` | none (empty) |
| Envelope `All components` [ft²] | `1162.5` | `1743.8` | `1162.5` |
| `q50` [cfm/ft²] | `0.0328` | `0.0766` | `0.0328` |
| Mean monthly shading factor (south Window) | `0.40075` | n/a (no Windows) | `1.000` |
| Heating demand [kBtu/ft²yr] | `3.81` | `8.76` | `2.52` |
| Cooling demand [kBtu/ft²yr] | `7.01` | `5.41` | `11.3` |
| Heating load [Btu/hr ft²] | `5.18` | `8.34` | `4.68` |
| Cooling load (from warning line) [Btu/hr ft²] | `4.36` | n/a | `6.4` |
| Overheating frequency [%] | `47.75` | n/a | `58.97` |

Load A `Retail` monthly shading factors for `C.4: Retail South 2x1.5 / Element`:

| Jan | Feb | Mar | Apr | May | Jun | Jul | Aug | Sep | Oct | Nov | Dec |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `0.614` | `0.429` | `0.335` | `0.297` | `0.302` | `0.327` | `0.315` | `0.284` | `0.314` | `0.368` | `0.555` | `0.669` |

Notes from live METr:

- Adding `House Shading` reduced `Retail`'s mean monthly south-window shading factor from `1.0` to `0.40075`, increased annual heating demand by `+1.29 kBtu/ft²yr` (`2.52` to `3.81`), and decreased annual cooling demand by `-4.29 kBtu/ft²yr` (`11.3` to `7.01`), while `All components` (`1162.5 ft²`) and `q50` (`0.0328 cfm/ft²`) stayed unchanged.
- In both `Retail` and `House`, the other Segment appeared solely under **Remaining elements** with Inner side `Outer air` and Outer side `Outer air`, and the 3D view showed `Retail Shading` as four solid unpunched walls without the window cutout.
- `House` has no transparent components, so METr went straight to results on **Check data** without offering **Calculate mean month shading**.
- METr displayed seasonal `S. WIN.` solar gains graphically only without numeric labels or tooltips; bar-height estimates are not reported as exact measurements here.
- Zero final METr errors across all three cases. Remaining warnings were expected from the synthetic fixture (zero bedrooms, targets above baseline, missing ventilation ducts and DHW distribution inputs, unmet cooling demand).

## Upstream follow-up filed

- [PH-Tools/PHX#255](https://github.com/PH-Tools/PHX/issues/255): pre-existing `merge_hb_faces` fallback appends `ref_face` when `len(parent_polygon) != 1` (untouched in `#254`, which fixed `merge_hb_shades` only).

## Closeout

SketchUp 26.1.188 quit cleanly via `host_bridge.py` (`closed 1 documents`), and no SketchUp app process remained running. Only the temporary Vivaldi task tabs were closed, with no cloud saves.

# Shared Building Segment exposure in SketchUp 2026 and METr

On 2026-12-20, [issue #766](https://github.com/ph-composer/ph-composer-skp/issues/766) passed closing acceptance on SketchUp 26.1.188 (macOS, Ruby 3.2.2) and live METr v1.98/2.75 (`metr.c3rro.com`) with synthetic fixtures. This is a host and consumer verification summary with no `cases.json` ledger row. Raw models, screenshots, exports and logs remain local outside the repository under gitignored `_private/host/issue-766-2026-12-20/`.

## Build provenance

- UI, Undo/Redo, preflight and both exports ran on `main` commit `b25d326d6968` (`build 3ed1571a67be`, API `1.182`, `PHX 1.61.30` via [PH-Tools/PHX#251](https://github.com/PH-Tools/PHX/pull/251), `honeybee-ph 1.33.92` via [PH-Tools/honeybee_ph#176](https://github.com/PH-Tools/honeybee_ph/pull/176), implementation merged in [PR #924](https://github.com/ph-composer/ph-composer-skp/pull/924)).
- Packaged RBZ (`dist/ph_composer.rbz`, `1,046` files, `10,200,115` bytes, `30,545,548` bytes installed, SHA-256 `63672b535ee2a0ef0515e1e7b8cf7d840c1833ab5b6b43c8b6994b946ea73808`) matched installed Plugins with 0 mismatches and 0 extras.
- Fresh reopen verification (`pid 42159`) loaded commit `8925c1027bdd` with the same `build 3ed1571a67be` after concurrent tooling-only merges (`#925` and `#927`) updated the checkout and installed Plugins.
- At closeout, `HEAD` was `a23bee391df2` (`#929`, docs and test targets); installed Plugins remained `8925c1027bdd` (`build 3ed1571a67be`) and were not modified during closeout.

## Synthetic fixture

- Two adjacent Zones sharing a `12.00 m²` solved `Surface` wall at `x = 5` (`Synthetic Wall 300mm`):
  - `House` (`Default` Building Segment, `n50 = 2.0 1/h`, `one_side_moderate_screening`, `Space House` `37.4 m³`, `94.0 m²` gross envelope area / `82.0 m²` excluding shared wall).
  - `Retail` (`q50 = 0.6 m³/(h m²)`, `several_sides_high_screening`, `Space Retail` `28.9 m³`, `80.0 m²` gross envelope area / `68.0 m²` excluding shared wall).
- One `Synthetic ERV` serving both Zones; synthetic Site/Climate (`40.78, -73.97`).

## SketchUp 26.1.188 checks

Executed via host bridge and Codex computer-use (`gpt-6.3-astra`, `node_repl` + `@oai/sky`).

- **Default state**: Zones listed `House` (`94`) and `Retail` (`80`) with `Wall 2` (`Surface` locked, `12`); neither Segment carried a `Not certified` tag. Opening `Retail` Settings showed **Included in Passive House certification** checked.
- **Export #1 (`both-certified.*`)**: Preflight reported `17` findings (`0` blocking), including `certification.limits_not_entered` on both `House` and `Retail`. Export completed.
- **Uncheck and Save**: Unchecking **Included in Passive House certification** on `Retail` and clicking **Save** displayed the `Not certified` tag on `Retail`'s heading in Zones.
- **Native Undo / Redo**: `Cmd+Z` removed the `Not certified` tag; `Cmd+Shift+Z` restored it.
- **Preflight and Export #2 (`retail-uncertified.*`)**: Preflight dropped from `17` to `16` findings, retaining `certification.limits_not_entered` on `House` only. Export completed (`2 Rooms · 12 Faces · 1 Surface pair`).
- **Bridge readback and fresh reopen**: Readback confirmed `Retail` (`stored: true`, `extension_status: "understood"`, `certified: false`) and `House` (`stored: false`, `certified: true`). Saving the disposable model, quitting SketchUp and reopening in a fresh process (`pid 42159`, `build 3ed1571a67be`, `commit 8925c1027bdd`) preserved `Retail` `certified: false`.

## Exported artifact checks

| Artifact set | Bytes (`hbjson` / `metr.json` / `report.html`) | HBJSON `is_certified` | METr shared wall (`idIC`, `idEC`) | METr `tightEnv50` (House / Retail) | HTML Export report |
| --- | --- | --- | --- | --- | --- |
| `both-certified` | `73,242` / `119,027` / `114,144` | `House: true`, `Retail: true` | `(1, 1)` in both Variants | `0.912195` / `0.6` | `House: Yes`, `Retail: Yes`; `House / Retail`, `1`, `12.00`, `Zone 1 (code 1)`, `Excluded` |
| `retail-uncertified` | `73,243` / `119,029` / `113,129` | `House: true`, `Retail: false` | `(1, -3)` in both Variants | `0.795745` / `0.6` | `House: Yes`, `Retail: No`; `House / Retail (not certified)`, `1`, `12.00`, `Space with the same inner conditions (code -3)`, `Included` |

Both HTML Export reports read `Converted by PHX 1.61.30, honeybee-ph 1.33.92.`

## Live METr v1.98/2.75 consumer checks

Executed via Codex computer-use (`gpt-6.3-astra`) in Vivaldi at `metr.c3rro.com` (IP units). Both files were loaded locally (`Project > Locally > Load`) with **Store & Sync in the cloud** unchecked throughout. No authentication or anti-bot gate appeared, and no project was saved. All screenshots were inspected directly before recording pass.

| Load | Variant | C.3 outer side | Component to conditioned space (ft²) | All components (ft²) | q50 (cfm/ft²) | Status | Heating / cooling demand (kBtu/ft²yr) | Heating load (Btu/hr ft²) |
| --- | --- | --- | ---: | ---: | ---: | --- | --- | ---: |
| A (`both-certified`) | `House` | `Zone 1: House` | not listed | `882.6` | `0.0499` | `PH case: 1, OK/Warning(s)` | `6.31` / `10.69` | `9.8` |
| A (`both-certified`) | `Retail` | `Zone 1: Retail` | not listed | `731.9` | `0.0328` | `PH case: 1, OK/Warning(s)` | `4.29` / `14.77` | `8.59` |
| B (`retail-uncertified`) | `House` | `Space with the same conditions` | `129.2` | `1011.8` | `0.0435` | `PH case: 1, OK/Warning(s)` | `6.31` / `10.69` | `9.9` |
| B (`retail-uncertified`) | `Retail` | `Space with the same conditions` | `129.2` | `861.1` | `0.0328` | `PH case: 1, OK/Warning(s)` | `4.42` / `14.7` | `8.92` |

Notes from live METr:

- Switching from Load A to Load B added `129.2 ft²` (`12.00 m²` rounded to one decimal place) to both `House` (`882.6` to `1011.8 ft²`) and `Retail` (`731.9` to `861.1 ft²`), and changed `House` `q50` from `0.0499` to `0.0435 cfm/ft²` (`0.912195` to `0.795745 m³/(h m²)`) while `Retail` stayed at `0.0328 cfm/ft²` (`0.6 m³/(h m²)`).
- METr's UI displays `Space with the same conditions` (omitting `inner`) for code `-3` and rounds component areas to one decimal place; the Export report displays `Space with the same inner conditions (code -3)`.
- No separate `n50` field appeared in the inspected METr views.
- Zero final METr errors across all four cases. Remaining warnings were expected from the bare synthetic fixture (zero bedrooms, targets above baseline, missing ventilation ducts and DHW distribution inputs); `Source energy` displayed `Infinity kWh/Person yr` because the fixture has zero occupants.

## Upstream follow-ups filed

- [PH-Tools/honeybee_ph#177](https://github.com/PH-Tools/honeybee_ph/issues/177): `Model`/`Room` duplication clones shared `BldgSegment` objects with identical identifiers.
- [PH-Tools/PHX#252](https://github.com/PH-Tools/PHX/issues/252): `from_HBJSON` `merge_faces=True` crashes with `AssertionError` when adjacent coplanar `Surface` faces contain apertures.
- [PH-Tools/PHX#253](https://github.com/PH-Tools/PHX/issues/253): PHPP re-export leaves stale `Areas`/`Windows` rows when surface or window count shrinks, causing `KeyError` in the shading writer.

## Closeout

SketchUp 26.1.188 quit cleanly via `host_bridge.py` (`closed 1 documents`), and no SketchUp process remained running.

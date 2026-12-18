# Issue #824: Apply Site location and True North to SketchUp

DATE: 2026-12-18
HOST: SketchUp 2026 (`26.1.188`), Ruby `3.2.2`, macOS
BUILD: `298d49b48bda` (commit `76e0509f2102`, clean tree, PR #890)
FIXTURE: fresh synthetic copies of the blank template (`verify.skp`, `verify-fault.skp`)
CONTROLLER: `tools/hostkit/host_bridge.py` + Codex Computer Use (`gpt-6.3-astra`, `node_repl` + `@oai/sky`)

## Stage 0 measurements (pre-implementation, blank template copies)

| Check | Result |
| --- | --- |
| Baseline never-geolocated template | `georeferenced?` false, `modified?` false; `ShadowInfo` Boulder template (`40.018309`, `-105.242139`, `TZOffset -7.0`, `NorthAngle 0.0`, `City "Boulder (CO)"`, `Country "USA"`); `GeoReference` matches lat/lon with `UsesGeoReferencing` false, `GeoReferenceNorthAngle 0.1557307335588798` |
| `ShadowInfo`-only operation | `modified?` remained false; `Edit > Undo` disabled; survived `Cmd+Z`, `Sketchup.undo`, and `abort_operation` |
| `ShadowInfo` + `GeoReference` (or generic Model attribute) in one operation | `Edit > Undo` enabled; native `Cmd+Z` reverted the attribute writes and `modified?`, while all four `ShadowInfo` keys remained; `abort_operation` behaved the same; save + fresh reopen persisted both |
| Direct `ShadowInfo[]=` write outside an operation after Undo | Left `modified?` false and kept `Edit > Redo` enabled; `Sketchup.redo` restored the attribute write while keeping the written `ShadowInfo` values |
| `NorthAngle` sign (NYC solar noon `2026-12-21T11:54:00Z`, top-down camera `+Y` up) | `0.0` straight `+Y`; `30.0` (`30.000000000000004`) 30 deg CW (east) of `+Y`; `-30.0` (wrapped `330.0`) 30 deg CCW (west) of `+Y`. Opposite PH-Composer `true_north_deg` (positive CCW from `+Y`), so conversion is `(-true_north_deg) % 360.0` |
| Native `Model Info > Geo-location > Set Manual Location...` (`42.3N`, `73.4W`) | Updates both `ShadowInfo` and `GeoReference` (`GeoReferenceNorthAngle` set to `358.9228530518939`, UTM grid convergence) and native Undo/Redo reverts and restores both. Model Info displays coordinates/City/Country from `ShadowInfo` and geo-located status from `GeoReference["UsesGeoReferencing"]` |

## Stage 1 end-to-end verification (installed build `298d49b48bda`)

| Check | Route | Result |
| --- | --- | --- |
| Live API version | Bridge | `API 1.175` |
| Climate tab before site is set | Codex CU (real HtmlDialog) | `Apply to SketchUp…` disabled with reason icon under `SketchUp shadows` |
| Confirmation dialog after NYC site (`40.7128`, `-74.006`, `10 m`, zone `14`, UTC `-5`) + `30°` True North | Public API setup + Codex CU click | Dialog displayed `40.018309° N` -> `40.712800° N`, `105.242139° W` -> `74.006000° W`, `0° from +Y (SketchUp 0°)` -> `30° from +Y (SketchUp 330°)`, `UTC −7` -> `UTC −5` |
| Apply write & untouched fields | Codex CU click + bridge readback | `georeferenced?` true, `ShadowInfo` (`40.7128`, `-74.006`, `330.00000000000006`, `-5.0`), `GeoReference` (`40.7128`, `-74.006`, `UsesGeoReferencing: true`, `LocationSource: "Manual"`), `GeoReferenceNorthAngle` unchanged (`0.1557307335588798`), `City: "Boulder (CO)"` and `Country: "USA"` unchanged |
| Model Info > Geo-location UI | Codex CU window screenshot | Displayed `This model is manually geo-located`, `40.712800N`, `74.006000W`, `USA`, `Boulder (CO)` |
| Viewport shadows & north line | Codex CU window screenshot | Orange north line and shadow pointed 30 deg CCW (upper-left) of green `+Y` |
| Edit menu Undo label | Codex CU (isolated session) | `Undo Apply Site to SketchUp` enabled; `Redo` disabled |
| Native `Cmd+Z` Undo | Codex CU + bridge + screenshot | Reverted `georeferenced?` false, `GeoReference` and `ShadowInfo` back to Boulder template (`40.018309`, `-105.242139`, `0.0`, `-7.0`); orange north line and shadow returned straight to `+Y` |
| Native `Cmd+Shift+Z` Redo | Codex CU + bridge + screenshot | Restored `georeferenced?` true, `GeoReference` and `ShadowInfo` back to NYC (`40.7128`, `-74.006`, `330.00000000000006`, `-5.0`); orange north line and shadow returned to 30 deg CCW |
| Save + fresh-process reopen | Bridge save/quit/relaunch | `georeferenced?` true, `modified?` false; `ShadowInfo`, `GeoReference`, and `Geolocation.read` all persisted |
| Mid-write `ShadowInfo` fault rollback (first Apply) | Bridge fault injection (`ensure` restored) | `status: "failed"`, `effect: "rolled_back"`, `georeferenced?` false, `ShadowInfo` and `GeoReference` restored to Boulder template, sync token `nil` |
| Failed repeat Apply after manual `NorthAngle = 45.0` | Bridge fault injection (`ensure` restored) | Normal Apply committed, manual `NorthAngle` set to `45.0`, repeat Apply failed with `effect: "rolled_back"`, `georeferenced?` true, `GeoReference` remained `40.7128`, and `NorthAngle` stayed `45.00000000000002` |

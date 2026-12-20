# Hostkit versions fixture verification in SketchUp 2026

On 2026-12-20, [issue #919](https://github.com/ph-composer/ph-composer-skp/issues/919) passed host verification on SketchUp `26.1.188` (macOS, Ruby `3.2.2`) using a disposable copy of `_private/host/blank-template.skp` (scale figure erased before `start`). This is a host-tooling verification summary with no `cases.json` ledger row. Raw logs and temporary fixtures remain local under gitignored `_private/host/issue-919-2026-12-20/`.

## Environment

- Branch / commit: `fix/issue-919-01` at `c529af60` (PR #938).
- Host: SketchUp `26.1.188`, Ruby `3.2.2`, macOS, with `ph_composer_host_bridge.rb` installed in SketchUp Plugins (`make bridge-install`).
- Extension: `ph_composer` `0.2.0a5` (`loaded: true`, 17 features including `PhComposer::BuildingVersions`).

## Observed results

| Step | Observed result |
| --- | --- |
| Initial active tool | `MeasureTool` on fresh `blank-template.skp` copy (`medium-work.skp`). |
| `PhComposerVersionsFixture.start("medium")` | Returned `{"size": "medium", "steps": 86}` and switched active tool to `SelectionTool`. |
| `PhComposerVersionsFixture.advance(90)` | Completed all 86 steps in one call (`geometry` 0.0 s, `make_zones` 0.7 s, `classify` 0.6 s, `solve` 0.2 s, `window_type` 0.0 s, `windows` 2.7 s, `spaces` 29.0 s, `equipment` 2.6 s, `ducting` 10.5 s, `piping` 7.2 s). |
| `counts` (pre-wrap) | `zones: 30`, `faces: 180`, `surface_faces: 54`, `window_units: 360`, `spaces: 180`, `ventilators: 10`, `ducting_groups: 10`, `piping_groups: 10`; `repeated_ids: {zones: 0, window_units: 0, spaces: 0}`; `findings: {}`. |
| Pre-wrap `zone_entry(0)` / `zone_faces` | 2-step `zone_path`; `zone_faces` returned 6 Faces by `zone_path` and by `Group`. |
| `save` (pre-wrap) | `medium-bvs3.skp` (`283,973` bytes, `69.9 ms`, 0 shared Group definitions). |
| `PhComposerVersionsFixture.wrap` | Wrapped Zones and Spaces in `Storey 1` (`52850`) inside `Building Version 1` (`49748`); reported 13 version records (`1` hot water system, `10` ventilators, `1` building segment, `1` option settings); `counts` unchanged (`0` repeated IDs, `{}` findings). |
| Post-wrap `zone_entry(0)` / `zone_faces` | 3-step `zone_path`; `zone_faces` returned 6 Faces by `zone_path` and by `Group`. |
| `save` (post-wrap) | `medium-v1.skp` (`284,133` bytes, `73.0 ms`). |
| `PhComposerVersionsFixture.add_versions(2)` | Created `Building Version 2` (`bvr_0c419de3b268`, 13 records, `604.9 ms`) and restored `Building Version 1` active (`hidden: false, locked: false`) with `Building Version 2` inactive (`hidden: true, locked: true`); `counts` unchanged (`0` repeated IDs, `{}` findings). |
| `save` (2 versions) | `medium-v2.skp` (`390,167` bytes, `82.7 ms`, 0 shared Group definitions). |
| `PhComposerVersionsMeasure.with_hidden_lock_state` | Observed `unlocked: [false]`, `locked: [true]`, and restored saved state `[true]`. |
| Closeout | `host_bridge.py quit` exited cleanly (`closed 1 documents`); no SketchUp process remained. |

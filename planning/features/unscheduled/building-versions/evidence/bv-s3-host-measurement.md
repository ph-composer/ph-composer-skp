# Building versions: BV-S3 host acceptance and BV-56 measurements

DATE: 2026-12-13
STATUS: Measured in SketchUp 26.1.188 on `main` (`b0e6f4633ff3`, `6defe85e170f`)
AUTHOR: Ed May, BLDGTYP, with Antigravity
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

Verified `BV-S3` ("The Building Group") on SketchUp 26.1.188 after all four implementation PRs merged to `main` ([#759](https://github.com/ph-composer/ph-composer-skp/pull/759), [#760](https://github.com/ph-composer/ph-composer-skp/pull/760), [#761](https://github.com/ph-composer/ph-composer-skp/pull/761), and the rollback-scope optimization [#762](https://github.com/ph-composer/ph-composer-skp/pull/762)). Sanitized machine-readable summary: [bv-s3/summary.json](bv-s3/summary.json).

## Run identity

| Item | Value |
| --- | --- |
| Host | SketchUp 26.1.188 on the BV-S0 machine (MacBook Pro, M1 Max, 64 GB, macOS 26.7.1) |
| Extension | `ph_composer` `0.2.0a5`, installed build `b0e6f4633ff3` from commit `6defe85e170f` ([#762](https://github.com/ph-composer/ph-composer-skp/pull/762), `commit_matches_head: true`, `dirty: false` before and after) |
| API version | `1.129` (`building_versions` queries, lifecycle operations, adoption, recovery, and native-copy finisher) |
| Benchmark files | Stamped BV-S2 copies (`small-{root,v1,v10}`, `medium-{root,v1,v10}`, `large-{root,v1,v2}`) plus publishable `small-root` / `small-v1` copies and `blank-template.skp` |

## Functional acceptance in SketchUp 26.1.188

| Check | Scope | Observed result on `b0e6f4633ff3` |
| --- | --- | --- |
| 1. `adopt_outside` on root file | Publishable `small-root.skp` (93 objects, 0 findings) -> `building_versions.adopt_outside` -> HBJSON comparison -> `Sketchup.undo` -> `Sketchup.redo` | `created_version: true`, `adopted_count: 21`, `outside_count: 0`, `preflight_blocking: 0`, `canonical_hbjson_equal: true` (`non_uuid_diffs: []`). 1 Undo restored `versioned: false` (`outside_count: 3`); 1 Redo restored the Building Group and records. |
| 2. `duplicate` & HBJSON parity | Publishable `small-v1.skp` -> `building_versions.duplicate` -> HBJSON comparison -> `Sketchup.undo` | `shared_definitions: []`, V1 hidden and V2 active/visible, identical `v1_zone_ids == v2_zone_ids` under distinct root paths, `preflight_blocking: 0`, `canonical_hbjson_equal: true` (`non_uuid_diffs: []`). 1 Undo removed V2 cleanly (`versions: 1`, V1 active/visible). |
| 3. First Zone & root adoption | Blank model -> root box -> `zones.make` -> 1 Undo -> 1 Redo -> second root box -> `zones.make` -> 1 Undo | First `zones.make` created the Building Group (`created_version: true`, `outside_count: 0`, `edit_path_length: 0`); 1 Undo removed both (`versioned: false`); 1 Redo restored them. Second root `zones.make` landed in the active Building Group (`adopted_into_version: true`, `outside_count: 0`); 1 Undo removed it. |
| 4. Lifecycle (`switch`, `set_locked`, `rename`, `set_existing`, `reorder`, `delete`) | Two-version `small-v2.skp` | `switch` flipped active/visibility (`bvr_000000000002` active, V1 hidden) and 1 Undo reverted. `set_locked(true)` blocked `zones.make` with `target.locked`, while `rename`, `set_existing`, and `reorder` succeeded; `set_locked(false)` unlocked and 1 Undo re-locked. `delete` erased V2 and 1 Undo restored it; `delete` on the last version refused `building_version.last_version`. |
| 5. Scene watch (`BV-57`) | Two-version `small-v2.skp` with `CameraOnly` (`use_hidden_objects: false`) and `ShowInactive` (`use_hidden_objects: true`) Scenes plus an undone marker edit on the Redo stack | Selecting `CameraOnly` left `visibility_agrees: true` and preserved Redo (`Sketchup.redo` restored `SceneRedomarker`). Selecting `ShowInactive` triggered `"Restore version visibility"` (`visibility_agrees: true`), and 1 Undo reverted only visibility (`visibility_agrees: false`, `SceneRedomarker` kept). |
| 6. Lost-version watch (`BV-21`, `BV-22`, `BV-36`, `BV-49`) | Explode active Building Group on `small-v2.skp` (Undo, Rebuild, Switch + `loose_action: "delete"`) and on `small-v1.skp` (`discard_lost` + `loose_action: "delete"`) | Explode populated `lost` (`cause: "exploded"`, `can_undo: true`, `can_rebuild: true`, `loose_child_count: 1`) and refused `zones.make` (`target.not_found`). 1 Undo restored the Building Group (`lost: null`). Re-explode + `rebuild` regrouped cleanly (`regrouped_count: 1`), reversed by 1 Undo. `switch(loose_action: "delete")` switched to V2 and erased `erased_loose_count: 1`; 1 Undo reverted switch and erasure (leaving `lost.cause: "unknown"` per `BV-36`). On `small-v1.skp`, `discard_lost(loose_action: "delete")` returned to `versioned: false`, reversed by 1 Undo. |
| 7. Native copy probe (`BV-58`) | Background bridge `Sketchup.send_action("copy:")` + `"pasteInPlace:"` on `small-v1.skp` | Both `send_action` calls returned `true` over the bridge with no Group pasted (`versions: 1`). Interactive macOS Copy/Paste and Option-Move gestures remain owed for a native UI sitting (`CopyWatch` finisher logic is verified offline and drop semantics were measured in BV-S1). |

## Lifecycle operation timings (`b0e6f4633ff3`)

Medians (min-max) across 3 runs on SketchUp 26.1.188 (`duplicate` on fresh `*-v1.skp` launches, `switch` alternating between V1 and V2 with panel open on multi-version files, `delete` on fresh launches deleting V2, and `switch_memory_10` RSS delta across 10 back-and-forth switches without panel capture).

| File | Duplicate ms (shared defs) | Switch Ruby ms | Switch to-last-frame ms (`snapshot` + `web_receive`) | Delete ms | 10-switch RSS open -> after (delta) |
| --- | ---: | ---: | ---: | ---: | --- |
| `small-v1` / `small-v10` | `56.6` (40.9-66.9) `[0]` | `12.6` (12.1-13.5) | `147.7` (142.2-169.9) (`72.7 + 37.6`) | `39.1` (34.3-42.8) | - |
| `medium-v1` / `medium-v10` | `632.6` (621.2-668.4) `[0]` | `118.0` (116.9-216.5) | `1,254.2` (1,199.3-3,246.8) (`663.7 + 291.8`) | `1,793.7` (1,771.1-1,801.3) | `657,728 -> 664,288 KB` (`+6.4 MB`) |
| `large-v1` / `large-v2` | `15,900.7` (14,997.4-15,996.4) `[0]` | `781.0` (730.3-806.7) | `10,072.4` (10,052.2-10,134.3) (`4,381.1 + 4,295.2`) | `14,755.5` (14,724.0-15,114.8) | `730,112 -> 766,704 KB` (`+35.7 MB`) |

### Impact of rollback-scope fix (`#762`: `7ea2c054381d -> b0e6f4633ff3`)

Pre-PR `#762` (`7ea2c054381d`), `BuildingVersions::Operations` attached `Operations::EntityScope.new([])` to every version command, recursively hashing all entities across all versions on each invoke:

- `small-v10` `switch_ruby_ms`: `87.5 -> 12.6 ms` (`-85.6%`).
- `medium-v10` `switch_ruby_ms`: `740.2 -> 118.0 ms` (`-84.1%`); `switch_to_last_frame_ms`: `1,751.7 -> 1,254.2 ms`; 10-switch RSS growth: `+175,344 KB (+171.2 MiB) -> +6,560 KB (+6.4 MiB)` (26.7x reduction).
- `large-v2` `switch_ruby_ms`: `1,462.7 -> 781.0 ms` (`-46.6%`). A direct step split on `large-v2` measured `BuildingVersions.index`: `0.1 ms`, `MutationScope#capture`: `0.3 ms`, `apply_flags` (`hidden=`, `locked=`, version state): `3.6 ms`, and SketchUp `model.commit_operation` (native visibility invalidation and observer dispatch for 200 Zones): `472.7 ms`. The remaining `to_last_frame` wall time (`10,072.4 ms`) is `#750`'s existing 200-Zone `panel.snapshot` (`4,381.1 ms`) plus `web.receive` (`4,295.2 ms`).
- Note: a run closing `PhComposer::Panel` via `hb launch` before closing the HtmlDialog hit one native SketchUp `SIGABRT` in `7ea2c054381d`; closing the panel dialog before launching subsequent models prevented teardown hangs in `b0e6f4633ff3`.

## Regression check vs BV-S2 (`301b9b0957f9`)

Repeated all 9 BV-S2 benchmark stems (3 runs each, median ms, active row counts in brackets). BV-S3's `SceneWatch`, `CopyWatch`, and `LossWatch` added no material regression relative to BV-S2:

| File | Zones | Faces | Spaces | Windows | Thermal bridges | Shading | Piping | Ducting |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| small-root | 3.6 [3] | 2.7 [18] | 11.1 [18] | 30.6 [36] | 0.8 [0] | 1.1 [0] | 0.7 [0] | 3.6 [0] |
| small-v1 | 3.0 [3] | 13.5 [18] | 10.2 [18] | 29.8 [36] | 1.4 [0] | 1.1 [0] | 0.3 [0] | 2.9 [0] |
| small-v10 | 4.0 [3] | 5.4 [18] | 10.5 [18] | 45.2 [36] | 2.3 [0] | 5.2 [0] | 2.2 [0] | 7.5 [0] |
| medium-root | 39.7 [30] | 35.3 [180] | 110.0 [180] | 315.7 [360] | 3.1 [0] | 12.1 [0] | 6.6 [10] | 55.7 [10] |
| medium-v1 | 37.8 [30] | 33.6 [180] | 108.2 [180] | 322.0 [360] | 3.5 [0] | 12.9 [0] | 7.8 [10] | 45.4 [10] |
| medium-v10 | 40.6 [30] | 36.2 [180] | 115.3 [180] | 340.0 [360] | 5.8 [0] | 15.7 [0] | 10.5 [10] | 51.2 [10] |
| large-root | 279.2 [200] | 273.8 [1,200] | 803.8 [1,200] | 2,373.8 [2,400] | 26.2 [0] | 79.3 [0] | 33.2 [60] | 321.4 [60] |
| large-v1 | 290.8 [200] | 281.8 [1,200] | 832.0 [1,200] | 2,234.6 [2,400] | 27.1 [0] | 83.9 [0] | 47.2 [60] | 335.8 [60] |
| large-v2 | 319.7 [200] | 305.0 [1,200] | 853.5 [1,200] | 2,366.6 [2,400] | 26.4 [0] | 90.7 [0] | 64.7 [60] | 364.8 [60] |

| File | Export walk ms | Preflight ms | Panel snapshot ms | Panel edit-to-frame ms | Solve preview ms | Solve apply ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| small-root | 29.7 (28.4-29.9) | 56.1 (51.2-58.4) | 64.7 (61.8-84.8) | 113.8 (106.4-127.6) | 3.2 (2.5-14.8) | 17.4 (17.1-19.4) |
| small-v1 | 30.6 (29.0-30.9) | 54.5 (52.7-55.0) | 66.6 (65.7-82.2) | 111.0 (109.7-122.2) | 2.5 (2.4-2.7) | 17.9 (16.2-21.2) |
| small-v10 | 40.8 (40.6-42.4) | 70.2 (56.1-73.2) | 70.3 (70.0-94.6) | 136.0 (135.6-169.7) | 2.9 (2.5-3.2) | 26.0 (19.3-40.9) |
| medium-root | 276.0 (257.7-318.0) | 566.2 (565.0-620.2) | 578.9 (561.7-631.4) | 825.7 (824.9-924.4) | 92.3 (91.8-94.6) | 238.7 (236.5-238.8) |
| medium-v1 | 267.9 (254.1-289.6) | 562.5 (554.1-579.1) | 652.1 (636.1-674.3) | 981.6 (931.1-1,032.6) | 101.1 (99.9-101.7) | 254.1 (249.5-257.9) |
| medium-v10 | 293.0 (285.0-319.6) | 616.2 (615.5-619.3) | 676.0 (654.1-679.8) | 1,051.3 (1,042.9-1,123.7) | 108.1 (107.4-132.9) | 306.9 (300.1-311.8) |
| large-root | 1,855.7 (1,852.9-1,912.4) | 4,189.0 (3,894.4-4,291.0) | 4,377.5 (4,057.4-4,396.1) | 7,935.5 (7,451.0-8,163.0) | 3,394.3 (3,355.4-3,734.1) | 4,644.0 (4,630.0-4,882.1) |
| large-v1 | 1,862.0 (1,847.1-2,018.0) | 4,023.9 (3,938.0-4,340.5) | 4,121.7 (3,910.5-4,206.1) | 8,120.9 (7,667.0-8,141.8) | 3,567.2 (3,513.1-3,630.9) | 4,946.7 (4,904.1-4,955.4) |
| large-v2 | 1,862.9 (1,820.3-2,169.0) | 4,040.2 (3,965.9-4,046.1) | 4,281.7 (4,076.6-4,287.6) | 8,360.4 (8,135.2-8,376.7) | 3,566.6 (3,495.4-3,766.5) | 5,188.5 (4,973.7-5,373.2) |

On `b0e6f4633ff3`, all 10-version vs 1-version BV-S3 reads hold well within BV-56 relative scaling (`medium-v10` vs `medium-v1`: `export_walk +9.4%`, `preflight +9.5%`, `panel_snap +3.7%`, `panel_e2f +7.1%`, `solve_preview +7.0 ms`, `solve_apply +52.8 ms`; `large-v2` vs `large-v1`: `export_walk +0.05%`, `preflight +0.4%`, `panel_snap +3.9%`, `panel_e2f +2.9%`, `solve_preview -0.6 ms`, `solve_apply +4.9%`).

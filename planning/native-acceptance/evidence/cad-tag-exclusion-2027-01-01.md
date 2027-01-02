# Excluded SketchUp tags and `CT01` in SketchUp 2027

DATE: 2027-01-01
STATUS: Complete. `CT01` passes (3/3 assertions) and all CT-3/CT-4 SketchUp 2027 checks pass on merged `main` (`6ab17b6597a3`, `build 722f935f86ef`).
AUTHOR: Ed May, BLDGTYP, with Antigravity (Gemini 4 Neon)
ISSUE: [#949](https://github.com/ph-composer/ph-composer-skp/issues/949)

This summary records the formal `CT01` native acceptance run and the CT-3/CT-4 SketchUp host checks for [#949](https://github.com/ph-composer/ph-composer-skp/issues/949) ("Exclude CAD by SketchUp tag or tag folder, set in Setup") on SketchUp `27.0.300` (macOS `26.7.1`, Ruby `3.4.9`). All fixtures are synthetic models built from `tools/hostkit/underlay_fixture.rb` and `tools/hostkit/make_zone_timing.rb`. Raw models and temporary scripts were deleted after recording.

## Build provenance

- Merged `main` commit: `6ab17b6597a34a96e73752078cebf9f8c4e7c15f` (after CT-1 [PR #970](https://github.com/ph-composer/ph-composer-skp/pull/970), CT-3 [PR #1125](https://github.com/ph-composer/ph-composer-skp/pull/1125), CT-4 [PR #1126](https://github.com/ph-composer/ph-composer-skp/pull/1126), and Design System [PR #12](https://github.com/ph-composer/ph-composer-design-system/pull/12)).
- Installed package: `dist/ph_composer.rbz`, `build 722f935f86ef`, RBZ SHA-256 `c02dc1c44f73a034a9dbecb4db75e92e7c6c903f01066f2d848ae1065e18994b`.
- `CT01` baseline fixture: synthetic 4-Zone / 4-Space model (`ct01-plain.skp`, SHA-256 `e59b5aea732a78bd10daf24d34932ac3949478addb8f2b2c4f3a5c6f0e73d884`, `composition: normal`, `control: bridge`).

## `CT01`: 1,000,000-Edge unmarked vs marked underlay extraction and preflight

Measured across five `Export::Collection.build` runs, `Export.preflight_findings`, and `Records::RecordFree` readings on three paired synthetic arms sharing the same 4 Zones and 4 Spaces:

| Arm | Drawing Edges | `passed_by` | First reading [ms] | Kept reading [ms] | Preflight [ms] (`count`) | Extraction median [ms] (5 runs) | Canonical document SHA-256 |
| --- | ---: | --- | ---: | ---: | ---: | ---: | --- |
| `ct01-plain.skp` | `0` | n/a | n/a | n/a | `18.798` (`39`) | `4.971` (`5.426, 4.752, 5.078, 4.971, 4.951`) | `bba596f5...c0098b` |
| `ct01-unmarked-1m.skp` | `1,000,000` (1 locked unmarked Group) | `[true]` | `172.634` | `0.032` | `208.252` (`39`) | `175.730` (`175.730, 176.369, 175.588, 179.685, 175.688`) | `bba596f5...c0098b` |
| `ct01-marked-1m.skp` | `1,000,000` (1 locked marked underlay) | `[true]` | `0.029` | `0.009` | `22.303` (`39`) | `5.706` (`5.706, 16.230, 5.001, 6.851, 5.294`) | `bba596f5...c0098b` |

- **Unmarked Group passed by and under 1 s**: `passed_by: [true]`, one uninterrupted `RecordFree` reading `172.634 ms` (cached lookup `0.032 ms`), median extraction delta `+170.759 ms` vs plain (limit `<= 1,000 ms`).
- **Byte-for-byte parity**: all three arms produced the exact same canonical export document SHA-256 (`bba596f5b72f03fd5191f26d787aa7333cc65e0a7c574f9c81dbab482dc0098b`) and exact same preflight findings SHA-256 (`a2dfb5304c9779d000daa84f26848159a3f1e942bcef20a1a2ff8b37c43df815`, `39` findings).

## CT-3 and CT-4: 1,000,000-Edge excluded tag folder, zero-read proof and timing

Opened `ct34-excluded-1m.skp` (the same 4-Zone / 4-Space model plus 1,000,000 CAD Edges in two 500,000-Edge locked Groups on tags `PLANS` and `SECTIONS` inside excluded SketchUp tag folder `00_CAD`, `persistent_id: 49058`, `excluded_groups: 2`, `kept_groups: 0`) in a fresh SketchUp 27.0.300 process (PID `45520`):

- **Zero-read proof (`ObjectSpace` live `Sketchup::Edge` count)**:
  - Before PH-Composer reads (after `GC.start`): `65` live Edges.
  - After `ph_composer.excluded_tags.get` and `ph_composer.excluded_tags.tags`: `65` live Edges (`+0`).
  - After `Export.preflight_findings` and five `Export::Collection.build` runs: `65` live Edges (`+0`).
  - After creating five 12-Edge candidate boxes (`+60` -> `125`), five committed edits (`+5` -> `130`), and five `ph_composer.zones.make` calls: `130` live Edges (`+0` CAD Edges touched).
  - **Positive control**: iterating `entities` on one excluded 500,000-Edge CAD Group immediately raised live Edges from `130` to `500,130` (`+500,000`).
- **Paired timing and export parity (5 runs each)**:
  - Export extraction median: `5.938 ms` (`6.048, 5.938, 12.200, 5.534, 5.326`) vs `4.971 ms` on `ct01-plain.skp` (`+0.967 ms`), with identical canonical document SHA-256 (`bba596f5b72f03fd5191f26d787aa7333cc65e0a7c574f9c81dbab482dc0098b`) and `39` preflight findings.
  - Committed edit median: `1.644 ms` (`2.089, 1.518, 1.733, 1.644, 1.479`) vs `1.567 ms` on `ct01-plain.skp` (`+0.077 ms`, `+4.9%`).
  - Make Zone median: `10.861 ms` (`13.368, 8.743, 8.435, 12.805, 10.861`) vs `12.160 ms` on `ct01-plain.skp` (`-1.299 ms`).

## CT-3 and CT-4: suggestion, safety, lifecycle, Undo, Locate and live panel

Verified on `ct01-plain.skp` in SketchUp 27.0.300 with separate bridge calls across every `Sketchup.undo` and panel open:

- **Export suggestion and Undo**: adding a 60,000-Edge locked CAD Group on `PLANS` caused `ph_composer.excluded_tags.suggest` to return `[["PLANS", 60000]]`. `ph_composer.excluded_tags.dismiss_suggestion` (`dismissed: true`) cleared suggestions (`dismissed: true`, `tags: []`). One `Sketchup.undo` restored `dismissed: false` and the `PLANS` suggestion.
- **Kept PH-Composer holders, preflight and Locate**: with folder `00_CAD` (`PLANS`, `SECTIONS`) excluded:
  - A Shading Group (`Neighbor house`) on `SECTIONS` and a Zone (`Living`) directly on `PLANS` both stayed kept (`kept_groups: 2`, messages `"Shading Neighbor house is on SECTIONS."` and `"Zone Living is on PLANS."`), surfaced 2 non-blocking `excluded_tags.holder_kept` preflight findings (`blocks_export: false`), and returned `located: true` from `ph_composer.excluded_tags.locate`.
  - Wrapping Zone `Living` (on `Layer0`) inside a Group `"First floor plan"` tagged `PLANS` kept the nested holder (`kept_groups: 2`, message `"Zone Living is inside the Group First floor plan, on PLANS."`), surfaced 2 non-blocking `excluded_tags.holder_kept` preflight findings, and returned `located: true` from `ph_composer.excluded_tags.locate`.
- **Rename, new tag, delete and Undo**:
  - Renaming folder `00_CAD` to `DRAWINGS` and adding tag `DETAILS` inside it preserved the exclusion by persistent ID (`name: "DRAWINGS"`, `stored_name: "00_CAD"`, `covered_tags` includes `"DETAILS"`).
  - Deleting folder `DRAWINGS` marked the entry `missing: true` showing stored name `"00_CAD"` with `excluded_groups: 0`; one `Sketchup.undo` restored `missing: false` and `name: "DRAWINGS"`.
  - Clearing excluded entries with `ph_composer.excluded_tags.set` (`entries: []`) and running one `Sketchup.undo` restored the `DRAWINGS` entry cleanly.
- **Live panel**: `PhComposer::Panel.show` opened and initialized the real Chromium `UI::HtmlDialog` (`panel_ready: true`, `panel_showing: true`) with `ph_composer.excluded_tags.summary` live in the Model session.

## End-of-sitting package verification

- **Installed-files comparison**: `acceptance_run.py package --rbz dist/ph_composer.rbz` matched all `1,108` entries against SketchUp 2027 Plugins with `0` mismatches and `0` extras (`rbz_sha256: c02dc1c44f73a034a9dbecb4db75e92e7c6c903f01066f2d848ae1065e18994b`).
- **Fresh-process readback**:
  - SketchUp 27.0.300 fresh launch (PID `45520`) loaded `build 722f935f86ef` / `commit 6ab17b6597a3` and passed all CT-3/CT-4 measurements and lifecycle checks. On close, PID `45520` segfaulted (`SketchUp-2027-01-01-221715.ips`, `DestroyElements` inside `CSketchUpModel::FreeObjects` / `_wrap_close`) because the ad-hoc test script called `building.entities.add_group(living)` outside `active_entities` (a SketchUp Ruby API hazard; no shipping code in `ph_composer.excluded_tags` calls `add_group`).
  - A follow-up fresh SketchUp 27.0.300 launch (PID `56586`, `build 722f935f86ef` / `commit 6ab17b6597a3`) re-ran the nested-wrapper holder check (`"Shading Neighbor house is inside the Group Site context, on PLANS."` and `"Zone Living is on SECTIONS."`, 2 non-blocking `excluded_tags.holder_kept` preflight findings, `locate_all_ok: true`), opened and closed the live Chromium panel (`panel_ready: true`, `panel_showing: true`, `panel_closed: true`), and quit cleanly (`closed 1 documents`, zero new crash reports).

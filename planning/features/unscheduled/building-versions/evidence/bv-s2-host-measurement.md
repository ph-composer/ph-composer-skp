# Building versions: BV-S2 functional parity and BV-56 host measurements

DATE: 2026-12-12
STATUS: Measured in SketchUp 26.1.188 on `main` (`301b9b0957f9`, `e72f62908ba7`)
AUTHOR: Ed May, BLDGTYP, with Antigravity
ISSUE: [#740](https://github.com/ph-composer/ph-composer-skp/issues/740)

Repeated the [BV-S0 / `#742`](bv-s0-main.md) host measurements on SketchUp 26.1.188 after `BV-S2` merged to `main` ([#753](https://github.com/ph-composer/ph-composer-skp/pull/753), [#754](https://github.com/ph-composer/ph-composer-skp/pull/754), [#755](https://github.com/ph-composer/ph-composer-skp/pull/755), [#756](https://github.com/ph-composer/ph-composer-skp/pull/756)), alongside live functional parity checks. Sanitized machine-readable summary: [bv-s2/summary.json](bv-s2/summary.json).

## Run identity

| Item | Value |
| --- | --- |
| Host | SketchUp 26.1.188 on the BV-S0 machine (MacBook Pro, M1 Max, 64 GB, macOS 26.7.1) |
| Extension | `ph_composer` 0.2.0a5, installed build `301b9b0957f9` from commit `e72f62908ba7` ([#756](https://github.com/ph-composer/ph-composer-skp/pull/756), `commit_matches_head: true`, `dirty: false` before and after the run) |
| Driver | `tools/hostkit/versions_measure.rb`, `tools/hostkit/versions_check.rb`, `tools/hostkit/interaction_probe.rb` (`measure.sh` stops on wrong build) |
| Files | Stamped BV-S2 copies of BV-S0's `small-{root,v1,v10}`, `medium-{root,v1,v10}`, and `large-{root,v1,v2}` (`V1` visible/unlocked, `V2..V10` hidden/locked, `:version`-home dictionaries moved off `model` onto each Building Group) |

## Functional parity in SketchUp 26.1.188

- **Per-version identity (`parity-identical-v2` on `small-v2.skp`):** Overwrote V2's Zone, Face, Stamp, Space, and Window Unit IDs to match V1 verbatim. Every table (`zones: 3`, `faces: 18`, `spaces: 18`, `windows: 36`, `options: 1`), `Export.preflight_findings` (`22` findings, `0` ambiguity/duplicate findings), and both scoped exports answered the single active version's data (`v1_zone_ids == v2_zone_ids == ["zon_864d342694e8", "zon_d94403e1d3ea", "zon_5ed3dfccc1bf"]`, distinct root paths `[49291, 49289, 48881]` vs `[49295, 49294, 49297]`, `v1_export_zones_match_v2: true`).
- **One-version HBJSON parity (`parity-root-vs-v1`):** Publishable `small-root.skp` vs `small-v1.skp` (93 objects, 0 unavailable, 0 findings each) produced `root_publishable: true`, `ver_publishable: true`, `extraction_sections_equal_normalized_paths: true`, and `canonical_hbjson_equal: true`.

## Table reads

Whole-Model reads, median ms of three runs (min–max), with active row counts in brackets. Inactive versions add zero rows on every file.

| File | Zones | Faces | Spaces | Windows | Thermal bridges | Shading | Piping | Ducting |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| small-root | 4.9 [3] | 4.3 [18] | 9.8 [18] | 28.1 [36] | 0.4 [0] | 1.1 [0] | 0.7 [0] | 3.1 [0] |
| small-v1 | 4.1 [3] | 6.6 [18] | 11.4 [18] | 38.3 [36] | 1.2 [0] | 4.1 [0] | 0.8 [0] | 8.2 [0] |
| small-v10 | 14.4 [3] | 8.3 [18] | 10.6 [18] | 42.0 [36] | 1.4 [0] | 4.3 [0] | 1.0 [0] | 9.5 [0] |
| medium-root | 35.3 [30] | 33.1 [180] | 102.2 [180] | 295.5 [360] | 3.3 [0] | 10.6 [0] | 5.2 [10] | 43.8 [10] |
| medium-v1 | 36.9 [30] | 32.7 [180] | 105.4 [180] | 302.6 [360] | 4.0 [0] | 12.7 [0] | 6.5 [10] | 45.5 [10] |
| medium-v10 | 37.8 [30] | 34.9 [180] | 113.2 [180] | 325.2 [360] | 3.4 [0] | 12.0 [0] | 9.5 [10] | 48.7 [10] |
| large-root | 277.0 [200] | 258.1 [1,200] | 789.8 [1,200] | 2,185.6 [2,400] | 24.0 [0] | 76.5 [0] | 29.0 [60] | 308.7 [60] |
| large-v1 | 280.8 [200] | 263.6 [1,200] | 816.4 [1,200] | 2,092.0 [2,400] | 25.0 [0] | 85.8 [0] | 49.5 [60] | 344.3 [60] |
| large-v2 | 292.7 [200] | 273.9 [1,200] | 840.7 [1,200] | 2,267.2 [2,400] | 28.1 [0] | 90.1 [0] | 76.1 [60] | 384.4 [60] |

## Export walk, preflight, panel refresh and Solve

Medians (min–max) of three runs (`BV-56` allows `max(10%, 50 ms)` for 10 versions over 1 version, and for 1 version over root).

| File | Export walk ms | Preflight ms | Panel snapshot ms | Panel edit-to-frame ms | Solve preview ms | Solve apply ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| small-root | 30.8 (27.6–30.9) | 52.1 (51.7–55.3) | 63.7 (58.2–83.1) | 105.9 (98.5–124.0) | 2.6 (2.6–2.7) | 17.2 (16.9–38.7) |
| small-v1 | 41.5 (41.2–42.8) | 67.0 (63.1–67.4) | 65.6 (64.8–85.7) | 123.1 (108.2–133.1) | 2.7 (2.4–2.7) | 18.1 (17.2–18.2) |
| small-v10 | 39.8 (38.7–40.7) | 65.7 (65.7–70.8) | 62.2 (60.6–82.7) | 126.5 (120.7–142.7) | 2.6 (2.6–2.8) | 16.5 (16.0–18.2) |
| medium-root | 271.0 (264.4–271.9) | 536.0 (533.1–571.0) | 562.9 (553.8–564.9) | 822.6 (790.1–855.6) | 97.0 (96.7–97.5) | 244.9 (242.9–246.9) |
| medium-v1 | 268.7 (263.9–275.0) | 567.9 (550.5–568.1) | 561.3 (554.7–609.2) | 837.8 (824.5–916.5) | 94.5 (94.0–97.4) | 239.4 (237.4–247.2) |
| medium-v10 | 275.5 (267.2–290.8) | 584.1 (573.0–586.8) | 628.5 (605.5–643.7) | 989.1 (982.9–1009.0) | 109.1 (105.9–130.2) | 303.9 (296.7–310.4) |
| large-root | 1,720.3 (1,668.2–1,934.6) | 3,712.3 (3,651.2–3,722.1) | 3,875.5 (3,830.6–4,173.9) | 7,157.9 (7,115.0–7,564.9) | 3,489.5 (3,417.5–3,530.5) | 4,636.2 (4,627.6–4,844.4) |
| large-v1 | 1,784.1 (1,762.2–1,866.2) | 3,896.5 (3,883.7–3,911.0) | 4,016.8 (3,911.5–4,280.5) | 7,881.3 (7,788.7–8,264.3) | 3,575.2 (3,535.6–3,591.5) | 4,929.6 (4,839.4–4,994.6) |
| large-v2 | 1,932.9 (1,876.0–1,940.4) | 3,946.0 (3,935.3–4,114.3) | 4,246.8 (4,240.1–4,255.8) | 8,336.7 (8,269.3–8,392.9) | 3,463.5 (3,408.1–3,522.4) | 4,788.5 (4,717.3–4,975.3) |

Export records and preflight findings stayed fixed (`small`: 92 records, 22 findings; `medium`: 835 records, 180 findings; `large`: 5,475 records, 1,174 findings).

## BV-56 assessment & zero-observer diagnostic

- **`small` (`v10` vs `v1` and `v1` vs `root`):** Passes all 14 metrics (`<= max(10%, 50 ms)`).
- **`large` (`v2` vs `v1` and `v1` vs `root`):** Batching `:full` pair `FaceRecordStep` updates ([#756](https://github.com/ph-composer/ph-composer-skp/pull/756)) and indexing face resolution cut `large-v1` `solve_apply` 6.2× from `30.7 s` (`BV-S0`/`#742`) to `4,929.6 ms` (`+6.3%` over `large-root`), and `large-v2` runs in `4,788.5 ms` (`-2.9%` vs `large-v1`). All `large` `v2` vs `v1` metrics stay within `max(10%, 50 ms)` (`panel_e2f` `+5.8%`, `panel_snap` `+5.7%`, `preflight` `+1.3%`, `export_walk` `+8.3%`); `large-v1` vs `large-root` `panel_e2f` sits at `+10.1%` (`7,881.3` vs `7,157.9 ms`).
- **`medium` (`v10` vs `v1`):**
  - 11 of 14 metrics pass `BV-56` (`zones` `+0.9 ms`, `faces` `+2.2 ms`, `spaces` `+7.4%`, `windows` `+7.5%`, `thermal_bridges` `-0.6 ms`, `shading` `-0.7 ms`, `piping` `+3.0 ms`, `ducting` `+3.2 ms`, `export_walk` `+2.5%`, `preflight` `+2.9%`, `solve_preview` `+14.6 ms`).
  - Three metrics exceed `max(10%, 50 ms)` narrowly on the 4,121-Group / 7,206-Face model:
    1. `solve_apply`: `239.4 -> 303.9 ms` (`+64.5 ms` / `+26.9%`, `14.5 ms` over the `+50 ms` floor; `3.4×` faster than `#742`'s `821 ms` on `medium-v1`).
    2. `panel_snap`: `561.3 -> 628.5 ms` (`+67.2 ms` / `+12.0%`, `11.1 ms` over `10%`; on prior build `0a1f6b10bff6` the identical snapshot code measured `618.0 -> 657.4 ms` = `+6.4%`, within GC variance across 3 runs; `web_receive_ms` was `145.9 -> 148.8 ms`).
    3. `panel_e2f`: `837.8 -> 989.1 ms` (`+151.3 ms` / `+18.1%`). On build `0a1f6b10bff6` (`medium-v10`), detaching 100% of `ContainerWatch` (`4,123` observed collections) and `Zones::Names` (`300` observed Zone Groups) observers shifted `panel_e2f` by only `17.1 ms` (`976.1 -> 959.0 ms`, `snapshot_ms` `620.3 -> 604.5 ms`), leaving a `~217 ms` non-snapshot gap vs `~118 ms` on `medium-v1`. That residual gap comes from SketchUp 26's native `~7 ms` per-yield UI timer / commit / redraw overhead across `Snapshot::Build`'s 8–9 `SECTION_BUDGET` (`40 ms`) turns on a 4,121-Group file; structural panel-refresh changes remain scoped to [#750](https://github.com/ph-composer/ph-composer-skp/issues/750).

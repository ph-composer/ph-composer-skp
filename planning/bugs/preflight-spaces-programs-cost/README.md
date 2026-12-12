# Preflight cost: the Spaces and Programs checks take seconds at 200 Zones

DATE: 2026-12-12
STATUS: Stage 0 profiled on SketchUp 26.1.188 (2026-12-12). Stage 1 small fixes scoped below; large bottlenecks split to [#750](https://github.com/ph-composer/ph-composer-skp/issues/750) and [#751](https://github.com/ph-composer/ph-composer-skp/issues/751)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#748](https://github.com/ph-composer/ph-composer-skp/issues/748)

## Defect

With the Windows read fixed (#742), the export preflight and the panel refresh after an edit are the slowest
reads. On SketchUp 26.1.188 with main at `68610d0f` (build `b6cf631786be`), on the synthetic Building Versions
files, one building and no versions:

| File | Preflight | Panel refresh after an edit |
| --- | ---: | ---: |
| medium (30 Zones) | 986 ms | 837 ms |
| large (200 Zones) | 8.0 s | 7.8 s |

The panel refresh takes 0.85 to 1.06 times the preflight on every medium and large file, so a user waits
about 8 s after each edit on a 200-Zone building.

## Stage 0 on the host

Measured on 2026-12-12 in fresh SketchUp 26.1.188 processes (Ruby 3.2.2) on installed build `b6cf631786be`
(commit `68610d0f7049`, `main` at `18b9601d`), on copies of `medium-v1.skp` (30 Zones, 360 Window Units,
180 Spaces) and `large-v1.skp` (200 Zones, 2,400 Window Units, 1,200 Spaces) under `_private/host/`. Driver,
probe and raw JSONL logs are in [evidence/s0/](evidence/s0/).

### Unwrapped medians and parity baselines

| Call | medium-v1 ms (range) | SHA-256 prefix | large-v1 ms (range) | SHA-256 prefix |
| --- | ---: | --- | ---: | --- |
| `ph_composer.spaces.export_preflight` | 228.0 (220.5–242.9) | `17b663795c976a7f` | 2,881.8 (2,874.7–2,926.6) | `17b663795c976a7f` |
| `ph_composer.programs.export_preflight` | 319.5 (312.3–346.6) | `cc139fd695e68922` | 2,592.5 (2,583.7–2,619.6) | `d266cab29152a84e` |
| `ph_composer.spaces.all` | 102.4 (101.9–117.4) | `050eb7c7cb0c6be5` | 804.8 (799.8–813.6) | `89c6fe0f8b237812` |
| `Export.preflight_findings` | 957.3 (922.7–977.6) | `d31f9fd8d701ef4b` | 8,112.8 (8,064.6–8,352.3) | `69425088487c2440` |
| `API.export_preflight` | 958.9 (957.0–977.0) | `6408b85498fe6fd7` | 8,132.9 (8,105.6–8,138.7) | `f9d9e66302e8aa7b` |

### Profiled preflight breakdown

| Phase | medium-v1 | large-v1 | Root cause |
| --- | ---: | ---: | --- |
| `Spaces::ExportProjection.preflight` | 237.4 ms | 2,784.4 ms | |
| &nbsp;&nbsp;`offset_findings` | 88.5 ms | 1,734.3 ms | Triple O(N²) (`zones.select`, `space_paths.any?`) + 6× `FaceCapture` per Zone (9,600 calls) |
| &nbsp;&nbsp;`Spaces::Reads.all` | 70.6 ms | 560.5 ms | Calls `Zones.all` (247 ms); `zone_rows` (61.3 ms, 41×) and `Membership.zone_row` (15.1 ms, 30×) are O(Zones × Spaces) |
| &nbsp;&nbsp;`metadata_findings` | 21.6 ms | 140.0 ms | Four separate entity-store walks |
| `ProgramPreflight.call` | 329.7 ms | 2,493.6 ms | |
| &nbsp;&nbsp;`Zones.all` (4 calls) | 128.6 ms | 971.9 ms | Called twice directly by `OccupancyState.read` and twice inside `Spaces::Reads.all` |
| &nbsp;&nbsp;`Spaces::Reads.all` (2 calls) | 126.0 ms | 1,058.4 ms | Called once in `ProgramPreflight.call` and once in `OccupancyReads::Inputs#initialize` |
| &nbsp;&nbsp;`OccupancyState.read` (2 calls) | 68.9 ms | 508.6 ms | Read once in `call` and once in `OccupancyReads.build` |
| &nbsp;&nbsp;`Zones::Faces.all` (1 call) | 23.1 ms | 172.4 ms | Floor area sum |
| &nbsp;&nbsp;`ExportPlan.findings` | 1.0 ms | 6.6 ms | Actual check logic is < 7 ms |
| Aggregate `Export.preflight_findings` | 935.9 ms | 8,133.7 ms | Runs contributors without shared `SnapshotReads`: `Zones.all` runs **8×** (1,882.6 ms) and `Spaces::Reads.all` **3×** (1,541.0 ms) |

### Panel refresh breakdown after edit (`large-v1`)

| Metric | medium-v1 | large-v1 | Notes |
| --- | ---: | ---: | --- |
| `edit_to_last_frame_ms` | 822.2 ms | 7,798.0 ms | Target (`BV-56`): < 2,000 ms |
| `ruby_turns_ms` (63 sections, 32 inventory handlers) | 565.1 ms | 3,980.7 ms | Top sections: `windows.units` 1,791.3 ms (`#742` Stage 2), `spaces.spaces` 654.2 ms (271.8 ms handler + `DeepCopy`), `zones.overview` 291.1 ms, `windows.unit_areas` 275.8 ms, `zones.faces.faces` 273.5 ms, `programs.occupancy` 125.1 ms, `zones.options` 121.1 ms |
| `web_receive_ms` | 135.9 ms | 3,068.2 ms | Full-snapshot JS parse, reducer, and DOM render in Chromium exceeds 2 s alone |

## Scope split: Stage 1 small fixes vs. separate refactors

### Stage 1 (small localized fixes, in scope for #748)

1. **`Spaces::ExportProjection.offset_findings` (`features/spaces/export.rb`):** Pre-index `zones_by_id` and `left_out_ids` (`Set`), replace `space_paths.any?` with a `Set` prefix check, and memoize `zone_points` once per Zone.
2. **`Spaces::Reads` (`features/spaces/reads.rb`, `features/spaces/scan/membership.rb`):** Add `Membership.index` for O(1) Zone lookup in `assemble`, and pre-group Space rows by `zone_path` in `zone_rows`.
3. **Shared `SnapshotReads` across preflight + `ProgramPreflight` reuse (`shell/dispatch.rb`, `export/preflight_result.rb`, `features/programs/export_preflight.rb`, `occupancy_reads.rb`):** Share one `SnapshotReads` across `Dispatch#export_preflight` and `Export.preflight_findings` (closed in `ensure`), and pass `raw_state` + `sums` from `ProgramPreflight.call` into `OccupancyReads.build` so standalone `programs.export_preflight` avoids duplicate `OccupancyState.read` and `spaces.all` calls as well.

### Filed separately (large architectural refactors)

- **[#750](https://github.com/ph-composer/ph-composer-skp/issues/750) — Panel refresh < 2 s at 200 Zones:** `web_receive_ms` alone is 3.07 s on `large-v1` alongside `windows.units.all` (1.64 s, `#742` Stage 2) and `SnapshotReads` `DeepCopy`. Inheriting the `BV-56` `< 2 s` panel-refresh target.
- **[#751](https://github.com/ph-composer/ph-composer-skp/issues/751) — Shared Model-walk reuse:** `Zones.inventory` (3 walks per call), `left_out_zones` (5 calls, 175 ms), and `metadata_findings` (4 walks, 161 ms). Scheduled with or right after `BV-S2` (`#740`), which refactors all `model.entities` walks onto `Scope`.

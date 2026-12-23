# Preflight cost: the Spaces and Programs checks take seconds at 200 Zones

DATE: 2026-12-12
STATUS: Merged to main: stage 1 ([PR #752](https://github.com/ph-composer/ph-composer-skp/pull/752), `c2b3f107`, 100% SHA-256 parity on SketchUp 26.1.188). Closed. Split from here: [#750](https://github.com/ph-composer/ph-composer-skp/issues/750), open, and [#751](https://github.com/ph-composer/ph-composer-skp/issues/751), done 2026-12-23 ([results](#shared-model-walks-751))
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

### Stage 1 (small localized fixes, PR [#752](https://github.com/ph-composer/ph-composer-skp/pull/752))

1. **`Spaces::ExportProjection.offset_findings` (`features/spaces/export.rb`):** Pre-index `zones_by_id` and `left_out_ids` (`Set`), replace `space_paths.any?` with a `Set` prefix check, and memoize `zone_points` once per Zone.
2. **`Spaces::Reads` (`features/spaces/reads.rb`, `features/spaces/scan/membership.rb`):** Add `Membership.index` for O(1) Zone lookup in `assemble`, and pre-group Space rows by `zone_path` in `zone_rows`.
3. **Shared `SnapshotReads` across preflight + `ProgramPreflight` reuse (`shell/snapshot_reads.rb`, `dispatch.rb`, `export/preflight_result.rb`, `export/preflight_view.rb`, `features/programs/export_preflight.rb`, `occupancy_reads.rb`):** Share one `SnapshotReads.shared` (`nil` generation, so panel caches like `VolumeContextRead` are never overwritten) across `Dispatch#export_preflight` and `Export.preflight_findings` (closed in `ensure`), and pass `raw_state` + `sums` from `ProgramPreflight.call` into `OccupancyReads.build` so standalone `programs.export_preflight` avoids duplicate `OccupancyState.read` and `spaces.all` calls as well.

### Stage 1 on the host

PR `#752` at `a657cf2d` (build `251561b328de`), SketchUp 26.1.188, fresh process per file, driver and raw logs in [evidence/s1/](evidence/s1/) ([parity.txt](evidence/s1/parity.txt)).

| File | Call | Stage 0 | Stage 1 | Speedup | Parity |
| --- | --- | ---: | ---: | ---: | --- |
| `medium-v1` | `spaces.export_preflight` | 228.0 ms | 176.7 ms | 1.29× | match (`17b663795c976a7f`) |
| `medium-v1` | `programs.export_preflight` | 319.5 ms | 195.7 ms | 1.63× | match (`cc139fd695e68922`) |
| `medium-v1` | `spaces.all` | 102.4 ms | 102.1 ms | 1.00× | match (`050eb7c7cb0c6be5`) |
| `medium-v1` | `Export.preflight_findings` | 957.3 ms | 540.6 ms | 1.77× | match (`d31f9fd8d701ef4b`) |
| `medium-v1` | `API.export_preflight` | 958.9 ms | 547.8 ms | 1.75× | match (`6408b85498fe6fd7`) |
| `large-v1` | `spaces.export_preflight` | 2,881.8 ms | 1,242.8 ms | 2.32× | match (`17b663795c976a7f`) |
| `large-v1` | `programs.export_preflight` | 2,592.5 ms | 1,393.6 ms | 1.86× | match (`d266cab29152a84e`) |
| `large-v1` | `spaces.all` | 804.8 ms | 744.5 ms | 1.08× | match (`89c6fe0f8b237812`) |
| `large-v1` | `Export.preflight_findings` | 8,112.8 ms | 3,743.2 ms | 2.17× | match (`69425088487c2440`) |
| `large-v1` | `API.export_preflight` | 8,132.9 ms | 3,764.1 ms | 2.16× | match (`f9d9e66302e8aa7b`) |
| `medium-v10` | `spaces.export_preflight` | 5,144 ms (BV-S0) | 1,866.3 ms | 2.76× (10.6× of v1) | — |
| `medium-v10` | `programs.export_preflight` | 3,794 ms (BV-S0) | 1,887.0 ms | 2.01× (9.6× of v1) | — |
| `medium-v10` | `Export.preflight_findings` | 12,820 ms (BV-S0) | 5,418.0 ms | 2.37× (10.0× of v1) | — |

On `large-v1`, `Spaces::ExportProjection.offset_findings` fell from `1,877.9 ms` to `205.8–222.1 ms`, `Spaces::Reads.zone_rows` from `61.3 ms` to `1.7 ms`, `Spaces::Membership.zone_row` from `15.1 ms` to `0.8 ms`, `Zones.all` across aggregate preflight from `8× (1,882.6 ms)` to `1× (241.4 ms)`, and `Spaces::Reads.all` from `3× (1,541.0 ms)` to `1× (188.8 ms)`. Across 10 medium versions (`medium-v10`), Spaces preflight now scales linearly (`10.6×`) rather than quadratically (`20.2×`).

### Filed separately (large architectural refactors)

- **[#750](https://github.com/ph-composer/ph-composer-skp/issues/750) — Panel refresh < 2 s at 200 Zones:** `web_receive_ms` alone is 3.07 s on `large-v1` alongside `windows.units.all` (1.64 s, `#742` Stage 2) and `SnapshotReads` `DeepCopy`. Inheriting the `BV-56` `< 2 s` panel-refresh target.
- **[#751](https://github.com/ph-composer/ph-composer-skp/issues/751) — Shared Model-walk reuse:** `Zones.inventory` (3 walks per call), `left_out_zones` (5 calls, 175 ms), and `metadata_findings` (4 walks, 161 ms). Scheduled with or right after `BV-S2` (`#740`), which refactors all `model.entities` walks onto `Scope`.

## Shared Model walks (#751)

Done 2026-12-23 in [PR #952](https://github.com/ph-composer/ph-composer-skp/pull/952) and [PR #953](https://github.com/ph-composer/ph-composer-skp/pull/953). One aggregate preflight now makes one Zone
walk (18 before), one walk for the entities carrying a record (6) and one Spaces scan (2). `zones.inventory` makes one
Zone walk (4). The contract is `HandlerRequest#shared_walk` (`context/CONTRACTS.md`, "Handler-side dependency reads").

SketchUp 26.1.188, `f165ec48` (build `5496d19b618c`) against `676449eb` (build `84678daadafa`). Each build ran in a
fresh process on the same two synthetic files, made with `versions_fixture.rb`. Medians of five calls, in ms. The
SHA-256 of every result matched between the builds, on both files.

| Call | 30 Zones | 200 Zones |
| --- | ---: | ---: |
| `Export.preflight_findings` | 456 → 342 | 3,361 → 2,588 |
| `API.export_preflight` | 459 → 351 | 3,314 → 2,564 |
| `zones.inventory` | 33 → 20 | 270 → 170 |
| `zones.export_preflight` alone | 15 → 11 | 131 → 109 |
| `spaces.export_preflight` alone | 183 → 159 | 1,311 → 1,220 |
| `programs.export_preflight` alone | 192 → 171 | 1,494 → 1,381 |
| `thermal_bridges.export_preflight` alone | 20 → 22 | 139 → 158 |
| `windows.export_preflight` alone | 64 → 72 | 494 → 543 |
| Panel snapshot, every section | 333 → 337 | 2,329 → 2,341 |

Thermal bridges and Windows measured 9 to 14% slower when queried alone. Part of that is the run: the export snapshot
inside the Windows check, which did not change, was 7 to 8% slower in the second process too. The new record walk with
its per-store read costs 1 to 9 ms more than the walk it replaces when nothing shares it. The two were not separated
further.

The raw results, with the walks counted in one extra call each, and the probe are in [evidence/s751/](evidence/s751/).
These files hold plain Zones only. A Zone left out of export, one made a component, one in a claimed Group, a copied one
and one that cannot be read are compared offline (`tests/ruby/shared_walk_test.rb`).

A panel build shares no walk, because the user can edit
between its turns, so its total is unchanged. The export snapshot was the largest walk still repeated; the
next section covers it.

## Shared export snapshot (#957)

Merged 2026-12-23 in [PR #959](https://github.com/ph-composer/ph-composer-skp/pull/959) (`52e747f3`). The Windows and Foundation interface preflights share one whole capture
(`Export::GeometrySnapshot.shared`), and Foundation interface reads the Zones' part of it. The contract is in
`context/CONTRACTS.md`, under `GeometrySnapshot`.

SketchUp 26.1.188, `28b7d990` (build `1331e5ad9f8d`) against `89ab575c` (build `5374aaf920d4`), each in a fresh process on
the same two files as above. Medians of five calls, in ms; the snapshot row is from one extra call. The SHA-256 of
every result matched between the builds, on both files.

| Call | 30 Zones | 200 Zones |
| --- | ---: | ---: |
| Snapshots in one `Export.preflight_findings` | 45 → 36 | 290 → 224 |
| `Export.preflight_findings` | 329 → 319 | 2,449 → 2,422 |
| `API.export_preflight` | 335 → 324 | 2,491 → 2,398 |
| `foundation_interface.export_preflight` alone | 26 → 25 | 197 → 198 |
| `windows.export_preflight` alone | 69 → 69 | 503 → 519 |
| Panel snapshot, every section | 328 → 315 | 2,290 → 2,197 |

Only the Zones-only capture goes away, and about 30 ms goes to freezing the shared snapshot and taking the Zones' part.
At 200 Zones the whole preflight's change (1 to 4%) is inside the run-to-run spread: the panel snapshot, which this
change does not touch, moved as much. The second build always ran after the first, and the Windows capture queried
alone, unchanged code, measured 8% slower there. Raw results, probe and script: [evidence/s957/](evidence/s957/).
These files hold plain Zones; geometry the export refuses is compared offline (`tests/ruby/shared_walk_test.rb`).

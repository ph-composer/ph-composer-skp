# Assembly Editor performance — Status

ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/891

## Stages

| Stage | Status | PR | Notes |
| --- | --- | --- | --- |
| `AE-01` | Implemented on branch | — | Active-pane rendering, sidebar double-render fix and memoization, hidden Assembly inventory skip (`perf/assembly-editor-ae-01`). `dense` `panelRepaintExpanded` 68.9 → 2.9 ms (23.8×), `editDimDeltaAndResult` 109.7 → 6.5 ms (16.9×), `sidebarRefreshOnly` 8.3 → 0.2 ms (41.5×). `make ci` + 5 Playwright checks green. |
| `AE-02` | Not started | — | Targeted selection, fast-path `action.result`, `paintPending()` fix, zero-scan hover |
| `AE-03` | Not started | — | Record-kind-scoped snapshot invalidation, Assembly `row_field`, `Snapshot.materials` and `Thermal.preview` fixes |
| `AE-04` | Not started | — | Final benchmarks, `docs-pass`, closeout |

## Benchmarks

### Baseline (main @ `c0361c4d2`, 2026-12-18)

Chromium JS (Playwright against `tools/ui-preview/`, median ms):

| Metric | `builder` (202 mats) | `dense` (12 Zones, 96 Faces, 248 mats) |
| --- | ---: | ---: |
| `panelRepaintFolded` | 18.9 ms | 60.0 ms |
| `panelRepaintExpanded` | 25.7 ms | 68.9 ms |
| `selectFolded` | 3.8 ms | 4.4 ms |
| `selectExpanded` | 9.9 ms | 10.8 ms |
| `sidebarRefreshOnly` | 7.9 ms | 8.3 ms |
| `editDimDeltaAndResult` | 51.0 ms | 109.7 ms |
| `actionResultOnly` | 23.1 ms | 67.8 ms |
| `addAndDelete` | 48.6 ms | 83.6 ms |
| `setMaterial` | 23.7 ms | 39.8 ms |
| `hoverSweep` (60 moves) | 5.6 ms | 5.5 ms |
| `builder_click_2raf_ms` | 65.9 ms | — |

Ruby (`tests/support/sketchup_stub`, 40 Zones, 240 Faces, 50 Materials, 20 Assemblies, median ms):

| Metric | Baseline |
| --- | ---: |
| `sections_total` | 67 |
| `snapshot_assemblies_only_ms` | 16.89 ms |
| `snapshot_full_ms` | 158.60 ms |
| `panel_segments_add_ms` | 189.78 ms |
| `panel_segments_update_ms` | 168.18 ms |
| `panel_segments_set_material_ms` | 191.00 ms |
| `panel_segments_remove_ms` | 168.73 ms |
| `panel_segments_add_bytes` | 33,221 B |

Note: offline Playwright and Ruby stub measurements are separate from native SketchUp host acceptance.

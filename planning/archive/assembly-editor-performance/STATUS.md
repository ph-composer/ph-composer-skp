# Assembly Editor performance — Status

ISSUE: [#1016](https://github.com/ph-composer/ph-composer-skp/issues/1016) for the SketchUp check; [#891](https://github.com/ph-composer/ph-composer-skp/issues/891) for the work, closed

## Stages

| Stage | Status | PR | Notes |
| --- | --- | --- | --- |
| `AE-01` | Merged to main | [PR #892](https://github.com/ph-composer/ph-composer-skp/pull/892) | Active-pane rendering, action-pane tracking for correlated `action.result`, sidebar double-render fix and memoization, hidden Assembly inventory skip (`perf/assembly-editor-ae-01`). |
| `AE-02` | Merged to main | [PR #893](https://github.com/ph-composer/ph-composer-skp/pull/893) | Targeted `Editor#select()` / `applySelection()`, keyed SVG reconciliation with cursor guard, `action.result` refresh fast-path with `_baseDisabled` tracking, refusal rebuild safeguard, zero-scan hover (`perf/assembly-editor-ae-02`). |
| `AE-03` | Merged to main | [PR #894](https://github.com/ph-composer/ph-composer-skp/pull/894) | Generic record-kind-scoped snapshot invalidation (`SnapshotReads::TrackedEngine` + `changed_owners` fallback + `row_splices` for Assemblies/Materials), single-pass `Snapshot.materials`, single-pass `Thermal.preview`, `context/TECH_STACK.md` and `context/EXTENSIBILITY.md` updates (`perf/assembly-editor-ae-03`). |
| `AE-04` | Complete | — | Final JS + Ruby benchmarks and Playwright checks verified on merged `main` (`ebc3c4c76`); `#891` closed. |
| `AE-05` | Merged to main | [PR #896](https://github.com/ph-composer/ph-composer-skp/pull/896) | Split `ph_composer.zones.faces.geometry` (API 1.176) to stop assigned-Face edits from invalidating geometry-only consumers (`24 -> 20` dirty sections); added generation-gated caches in `Zones::Faces` and `Assemblies::Snapshot` (embedded record ID); structural `sameValue` + adapter `sameRow` in `library/rows.js` (`41cb72586a85`, SketchUp 2026 build `2eb712213757`). |

## AE-06 native scope

Case `AE06` extends the Assembly Builder coverage in `E04` for [#1016](https://github.com/ph-composer/ph-composer-skp/issues/1016).
Compare drawing, values and thermal results after selection, insertion, assignment, resizing, mirroring
and deletion. Check native history, an external edit, three dependent panes and click timing at 40 Zones.
Record defects independently. See the [observations](../../native-acceptance/evidence/assembly-builder-2027-01-01.md).

## Benchmarks

### Baseline (`main` @ `c0361c4d2`, 2026-12-18) vs Final (`main` @ `ebc3c4c76`, 2026-12-18)

Chromium JS (Playwright against `tools/ui-preview/`, median ms):

| Metric | `builder` base | `builder` final | Speedup | `dense` base | `dense` final | Speedup |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `panelRepaintFolded` | 18.9 ms | **0.3 ms** | **63.0x** | 60.0 ms | **1.0 ms** | **60.0x** |
| `panelRepaintExpanded` | 25.7 ms | **0.3 ms** | **85.7x** | 68.9 ms | **1.0 ms** | **68.9x** |
| `selectFolded` | 3.8 ms | **0.4 ms** | **9.5x** | 4.4 ms | **0.3 ms** | **14.7x** |
| `selectExpanded` | 9.9 ms | **0.3 ms** | **33.0x** | 10.8 ms | **0.2 ms** | **54.0x** |
| `sidebarRefreshOnly` | 7.9 ms | **0.1 ms** | **79.0x** | 8.3 ms | **0.2 ms** | **41.5x** |
| `editDimDeltaAndResult` | 51.0 ms | **2.6 ms** | **19.6x** | 109.7 ms | **3.9 ms** | **28.1x** |
| `actionResultOnly` | 23.1 ms | **0.3 ms** | **77.0x** | 67.8 ms | **1.1 ms** | **61.6x** |
| `addAndDelete` | 48.6 ms | **3.8 ms** | **12.8x** | 83.6 ms | **5.6 ms** | **14.9x** |
| `setMaterial` | 23.7 ms | **1.8 ms** | **13.2x** | 39.8 ms | **2.7 ms** | **14.7x** |
| `hoverSweep` (60 moves) | 5.6 ms | 5.7 ms | 1.0x | 5.5 ms | 5.4 ms | 1.0x |
| `builder_click_2raf_ms` | 65.9 ms | 65.7 ms | 1.0x | — | — | — |

Ruby (`tests/support/sketchup_stub`, 40 Zones, 240 Faces, 50 Materials, 20 Assemblies, median ms):

| Metric | Baseline | Final | Improvement |
| --- | ---: | ---: | ---: |
| `sections_total` | 67 | 67 | — |
| `snapshot_assemblies_only_ms` | 16.89 ms | 15.43 ms | 1.1x |
| `snapshot_full_ms` | 158.60 ms | 158.40 ms | 1.0x |
| `panel_segments_add_ms` | 189.78 ms | **25.25 ms** | **7.5x** |
| `panel_segments_update_ms` | 168.18 ms | **23.98 ms** | **7.0x** |
| `panel_segments_set_material_ms` | 191.00 ms | **25.27 ms** | **7.6x** |
| `panel_segments_remove_ms` | 168.73 ms | **23.48 ms** | **7.2x** |
| `panel_segments_add_bytes` | 33,221 B | **3,053 B** | **10.9x smaller** |

### `AE-05` assigned-Face Ruby benchmark (`tests/support/sketchup_stub`, 40 Zones, 240 assigned Faces, 50 Materials, 20 Assemblies, median ms)

| Metric | Before `AE-05` | After `AE-05` | Improvement |
| --- | ---: | ---: | ---: |
| `dirty_sections_count` | 24 | **20** | -4 sections |
| `snapshot_assemblies_only_ms` | 14.72 ms | **8.27 ms** | **1.78x** |
| `snapshot_full_ms` | 162.90 ms | 152.27 ms | 1.07x |
| `panel_segments_add_ms` | 145.83 ms | **46.24 ms** | **3.15x** |
| `panel_segments_update_ms` | 145.94 ms | **47.78 ms** | **3.05x** |
| `panel_segments_set_material_ms` | 148.67 ms | **45.96 ms** | **3.23x** |
| `panel_segments_remove_ms` | 144.94 ms | **44.86 ms** | **3.23x** |

## Follow-ups & Verification Boundaries

- **Table row-action icon regression**: Tracked separately in [#895](https://github.com/ph-composer/ph-composer-skp/issues/895) (`src/ph_composer/html/table.js`).
- **App-wide performance audit follow-up**: Read-only `gpt-6.3-astra` audit findings across Windows, Mechanical, Spaces, `AttachedZone`, Library, Programs, and Settings/no-op actions filed in [#898](https://github.com/ph-composer/ph-composer-skp/issues/898).
- **Offline verification**: `make ci`, `tests/panel_record_invalidation_test.rb`, `tests/assembly_editor_test.js`, `tests/library_sidebar_test.js`, and all 10 Playwright checks (`assembly_center`, `assembly_hover`, `assembly_layer_drag`, `assembly_layer_tools`, `assembly_perimeter`, `builder`, `dimension`, `inventories`, `panel_policy`, `library`) passed.
- **Native SketchUp host acceptance**: [Checked on SketchUp 26.1.188](../../native-acceptance/evidence/assembly-builder-2027-01-01.md) for [#1016](https://github.com/ph-composer/ph-composer-skp/issues/1016). The stale accessible name after a Layer move is tracked in [#1127](https://github.com/ph-composer/ph-composer-skp/issues/1127).
- **Pre-existing preview fixture gap (not modified)**: `make ui-fuzz UI_FUZZ_FIXTURES=builder UI_FUZZ_STEPS=60` hit `tools/ui-preview/host.js:1799` reading `host.windows.settings.default_install_depth_m` on the `builder` fixture (unrelated to Assemblies).
- **Review tooling note**: `agy` (`gemini-4-neon-high`) inside `codex_pr_review.py` hit `auto-denied tool use: Bash` and stalled on PRs `#892` and `#894`; both reviews ran on `gpt-6.3-astra` with Claude Sonnet cross-family verification (0 dropped).

# Plan: Assembly Editor performance

ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/891

## Target

At least 2× improvement on every Assembly Editor interaction (select a Layer-Segment, add a
Layer-Segment, delete a Layer-Segment, change a dimension, set a Material), with no UI/UX regression
and all `REVIEW.md` contribution and host invariants preserved.

## Stages

| Stage | Branch | Scope | Review lane |
| --- | --- | --- | --- |
| `AE-01` | `perf/assembly-editor-ae-01` | Active-pane panel rendering (`panel.js`), sidebar double-render fix and memoization (`library/sidebar.js`, `library/rows.js`), hidden Assembly inventory skip (`features/assemblies/section.js`) | `gemini-4-neon-high` |
| `AE-02` | `perf/assembly-editor-ae-02` | Targeted selection (`canvas.js`, `inspector.js`, `stage.js`, `editor.js`), fast-path `action.result` refresh, `paintPending()` intrinsic disabled tracking, zero-scan hover | `gemini-4-neon-high` |
| `AE-03` | `perf/assembly-editor-ae-03` | Record-kind-scoped snapshot invalidation (`session/panel_generations.rb`, `session/model_session.rb`, `shell/dispatch.rb`, `shell/snapshot_reads.rb`, `shell/handler_request.rb`, `shell/snapshot.rb`, `shell/panel_presentation.rb`), Assembly `row_field`, `Snapshot.materials` and `Thermal.preview` fixes | `--level deep` |
| `AE-04` | (docs/closeout) | Final before/after benchmarks, `docs-pass` (`context/TECH_STACK.md`), closeout ledger | n/a |

## Invariants

- Do not touch `REVIEW.md` human-merge paths (`core/records/`, `core/model_operation.rb`, `shell/api.rb`,
  `agent_access/`, `tools/rbz/`, `tools/runtime/`, `.github/workflows/`, `Makefile`).
- Zero feature-specific branches in `shell/` or `session/`.
- Preserve `assembly_hover_checks.cjs` 120 ms CSS hover delay in `assembly.css`.
- Regenerate `make panel-manifest && make runtime-manifest` after any `src/ph_composer/html/` edit.
- Separate offline verification (Playwright + Ruby stub + `make ci`) from native SketchUp host acceptance.

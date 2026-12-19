# Review instructions

Repository-wide pull-request review calibration for PH-Composer. Applies to `codex_pr_review.py` and `/code-review`. Keep all path-specific rules here rather than inside `src/ph_composer/` so nothing enters `dist/ph_composer.rbz` or the runtime manifest.

## Severity calibration

- **P0 / P1 (Important — fix before merge):**
  - SketchUp transaction or Undo/Redo corruption, silent model mutation during reads, or broken observer ordering / active edit path handling.
  - Ruby 3.2.2 or Chromium 137 runtime breakage.
  - Agent Access listener, grant, token, or origin-binding security hole.
  - SKP persistence, `user_data`, or structured extension payload loss across supported round trips.
  - HBJSON translation or public operation contract break without the required API minor version bump and doc sync.
  - Licensed PHI/Phius material, client data, or personal home paths entering tracked files.
  - Breaking contribution boundaries by adding feature-specific branches in `shell/`, `session/`, or export orchestration.
  - A demonstrated performance regression that repeatedly traverses Model geometry for unrelated record edits, introduces unbounded work on selection or pointer movement, or materially slows a common editing gesture on a populated Model.
- **P2:** Functional defect with a workaround, a missing test for a stated refusal, cancellation, or failure path, or an avoidable snapshot dependency, duplicate projection, hidden-view paint, full inventory transfer, or comparator defect with a traced path and demonstrated increase in work.
- **P3 (Nit):** Readability or consistency polish from `context/CODING_STANDARDS.md`. Never promote Ruby readability polish to P1. Classify performance findings using measured latency or deterministic work counts — a nested loop, cache miss, or `replaceChildren` alone is insufficient evidence.
- **Pre-existing:** Latent defect already in the codebase before this PR; set `pre_existing: true` and do not block merge.

## Nit cap

Report at most 5 `P3` nits on Round 1, and 0 `P3` or `Pre-existing` findings on incremental Round 2+.

## Do not report

- Anything CI already enforces via `make ci`: RuboCop (`Layout/*`, enabled `Lint/*` correctness and `Lint/RedundantCopDisableDirective` cops, and `Security/*` cops in `.rubocop.yml`), `make typecheck-ruby` (`tools/rbs_generate.rb --check` freshness over `sig/generated/` plus `steep check` on `Steepfile`), `make lint-architecture` (foundation-vs-feature isolation, feature `:requires` honesty, pure-vs-host path classifiers on always-pure roles and `DEFAULT_PURE_FEATURES`, raw `start_operation`/`commit_operation`/`abort_operation` transaction guard, and `src/` escape-hatch comment guard), ESLint (ES2025 syntax, declared globals, `*.pure.js` stripped browser/timer/`sketchup` globals, `eqeqeq`, `no-alert`, `NodeList.forEach` ban, `sketchup` global/property isolation, `.innerHTML` and feature timer guards, and unused `eslint-disable`), `make typecheck-js` (`tsc --noEmit` on `// @ts-check` panel JS files and `types/*.d.ts`), `make lint-css` (`border-radius != 0` + visible partial `border-*` ban and raw `#hex` budget), Ruff (including `TID251` lazy `stack.load` import guard), `ty`, `panel-manifest-check` (including non-feature isolation, cross-feature dependency allowlist, and `*.pure` DOM/UI-dependency ban), `tests/feature_map_test.rb` and `tests/feature_map_test.js` (`tools/ui-preview/feature_map.json` freshness and check coverage), `lint-citations`, `lint-paths`, `help-check`, `runtime-check`, `rbz-check`, and the Ruby 3.2.2 syntax check.
- Duplicate findings for direct calls covered by architecture lint (transparent adapter aborts and literal start flags, edit-path assignments, recognizable Model receivers, feature `Panel` references, direct request constructors and literal record dictionary writes). Review indirect access and actual transaction behavior.
- Duplicate reports of a missing API minor for a detected declaration change, competing recorded golden writers, missing built-in section dependencies, duplicate highlight declarations or missing preview collector calls. Review compatibility, dependency accuracy, unseen side effects and actual browser evidence.
- Generated or vendored files: `docs/API_REFERENCE.md`, `src/ph_composer/agent_access/guide.md`, `dist/`, `vendor/`, `src/ph_composer/vendor/`, `Gemfile.lock`, `pnpm-lock.yaml`, `uv.lock`.
- Missing native SketchUp host acceptance evidence as a code defect (it is an open host gate, not proof of a bug).

## Evidence requirement

Every finding must cite `file:line` in source and trace the actual call, read, or write path. Never infer behavior from symbol names, and never claim data loss without tracing persistence or round-trip writes. Report a repeating bug class once and list sibling call sites.

## Always check

- Contribution boundaries (`context/EXTENSIBILITY.md`): built-in features use the same public contracts as outside extensions.
- Separation of concerns: pure Ruby domain logic isolated from SketchUp API calls; read operations free of mutation or UI side effects.
- Ruby 3.2.2 floor and Chromium 137 classic-script floor; `Data.define` is admitted for immutable value objects, and other syntax newer than Ruby 2.7 only where `context/CODING_STANDARDS.md` admits it.
- Error taxonomy (`src/ph_composer/core/errors.rb`: `UserError`, `CodedError`, `InternalError`; no bare `Error` at user edges) and refusal messages. Refused mutations end with `Nothing was written.` exactly once. Queries and previews omit it.
- SketchUp host invariants (`context/SKETCHUP_HOST_BEHAVIOR.md`): Undo/Redo, observer ordering, active edit paths, and per-Model state.
- Zero licensed PHI/Phius/client material or personal home paths in tracked files.
- Performance end-to-end trace on interactive changes: follow initiating action → proposal steps → generation changes → snapshot section selection → nested queries → publication → panel render. Exercise populated relationships (assigned Faces, hosted Window Units, `AttachedZone`, linked equipment, referenced catalog records) plus unchanged and refused actions. Distinguish sections evaluated, geometry/projection calls, bytes transmitted, and DOM paints.

## Path-specific checks

- **`src/ph_composer/agent_access/` and `src/ph_composer/shell/api.rb`:** Loopback-only listener, token/grant validation, explicit model/session targeting, stale-state refusal, panel-closed parity, and API minor version bump with `context/AGENT_INTERFACE.md`, `docs/AGENT_GUIDE.md`, and `guide.md` kept in sync.
- **`src/ph_composer/html/`:** Classic scripts targeting Chromium 137, `Array.prototype.forEach.call` instead of `NodeList.forEach`, no blocking `alert`/`confirm`/`prompt`, no CSS `border` combined with `border-radius` on cards or boxes, glob-based file discovery, and Design System re-sync when changing `*.css` or shared UI kit parts. Confirm PRs that change visual UI or UX include an embedded validation screenshot of the affected tab, component, menu, or dialog (synthetic preview only). Verify hidden panes, subtabs, and tables skip unnecessary projection and DOM painting across both `panel.delta` and `action.result`; test memoization against freshly deserialized (JSON-round-tripped) nested objects and every visibly rendered field; check pointer, hover, scroll, and selection handlers for whole-document queries, interleaved layout reads/writes, and full SVG/table rebuilds.
- **`src/ph_composer/shell/` (snapshot/session) and feature snapshot sections:** Inspect transitive `record_kinds` dependencies on cold and warm reads and assert observed kinds directly (a same-owner refresh does not prove tracking). Justify any new whole-Model invalidation, repeated geometry traversal, duplicate snapshot section, or unbounded `records` inventory omitting `row_field`.
- **Static-typing PRs (`// @ts-check`, JSDoc, `types/*.d.ts`, RBS/Steep):** Treat any runtime initializer, default value, or null/truthiness guard added to satisfy the type checker as a behavior change, not annotation-only noise, and audit every non-comment diff line independently. Check that eagerly populating a cached field on creation (such as `item: item` or `row: row`) does not defeat downstream first-paint or diff guards (`!x.y || x.y !== next`, `entry.row === row`), and prefer widening a type declaration (such as `string | null`) over adding a runtime guard that drops valid `null` rollbacks or resets. Confirm `make ui-checks` was run whenever a typing PR modifies runtime statements in shared panel kit modules (`src/ph_composer/html/*.js`).
- **`src/ph_composer/export/` and `src/ph_composer/python/`:** Detached export contract, explicit SI units, lazy `stack.load`, exporters consuming HBJSON alone, and no unvalidated `user_data` exported arbitrarily.
- **`src/ph_composer/core/` (`model_operation.rb`, `records/`, `operations/`):** Named value objects at module boundaries, `fetch` for required keys and `dig` for optional paths, and metadata/extension payload preservation across round trips.

## Always require human merge

When a PR touches any path below, do not auto-merge (`--merge`); pause and hand over to Ed:

- `src/ph_composer/agent_access/`
- `src/ph_composer/core/model_operation.rb`
- `src/ph_composer/core/records/`
- `src/ph_composer/shell/api.rb`
- `tools/rbz/`
- `tools/runtime/`
- `.github/workflows/`
- `Makefile`

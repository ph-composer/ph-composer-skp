# Panel performance contract

DATE: 2026-12-18
STATUS: Complete 2026-12-19. Six PRs merged. Verified offline.
AUTHOR: Codex
ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/898

An edit should update every affected result once. Keep authoritative recovery for unknown
changes, Undo and Redo. Preserve row order and identity, draft guards, selection, Locate,
late command results and viewport-initiated dialogs. Keep public query and export shapes
stable. Exclude the separate table icon issue #895.

Use the work counts from [#898](https://github.com/ph-composer/ph-composer-skp/issues/898)
to tighten the snapshot registry, blast radius and hidden paint tests in the owning PR.
Run focused checks, relevant synthetic browser checks and make ci. Record native evidence
separately. Low-priority work depends on demonstrated benefit or populated model profiling.

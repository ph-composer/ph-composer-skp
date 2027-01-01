# Panel keyboard focus and announcements

DATE: 2026-10-03
STATUS: Complete 2027-01-01 (PRs #1109, #1110, #1111 merged; SketchUp 27.0.300 keyboard check passed; #1008 closed)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#1008](https://github.com/ph-composer/ph-composer-skp/issues/1008)

The [UI and UX refinement](../ui-ux-refinement/STATUS.md) pass noted places where
keyboard focus falls to the page after an action, and two where a screen reader is told nothing.
A pointer user sees no fault in any of them. They are gathered here because most share one cause:
a surface that rebuilds its markup on every repaint or temporarily disables a focused button while
a host request runs.

| ID | Where | What happens | Fix |
| --- | --- | --- | --- |
| K1 | Export header | The tab is rebuilt on every repaint, so the export buttons and Cancel export lose focus | `ui.focusKeeper` in `sections/export.js` (PR #1110) |
| K2 | Assembly Builder | Partly fixed by [PR #893](https://github.com/ph-composer/ph-composer-skp/pull/893): an unchanged Assembly is no longer rebuilt, and a selected or new Segment gets focus back. After a toolbar action that changes the Assembly, the pressed button still loses it | `ui.focusKeeper` in `features/assemblies/{editor,inspector,header,stage,layer_tools}.js` (PR #1110) |
| K3 | Window Types, anchor bubble | After an anchor choice re-arms a placing tool, focus falls to the page | `ui.focusKeeper` in `features/windows/placement.js` (PR #1111) |
| K4 | Assemblies, "+ New Assembly" | After a refused New Assembly, focus is not returned to the button | `ui.focusKeeper` in `features/assemblies/section.js` (PR #1111) |
| K5 | Zones / Geometry, "Show all" | Focus drops to the page | `attach`/`inspect`/`painted` handoff to the first newly revealed Face row in `features/zones/faces_view.js` (PR #1111) |
| K6 | Inventory sort toggle | The state change is not announced to a screen reader | `.phc-sr-only[role="status"]` sort announcement in `view_controls.js` and `column_menu.js` (PR #1109) |
| K7 | Library | A surface that is not a kit `Inventory` shows, and so announces, no count | Always-exposed `.phc-sr-only[role="status"]` count live region in `library/sidebar.js` and `library/rows.js` (PR #1109) |

## Kit decision (2026-12-31)

All seven rows (K1–K7) were reproduced on `main` (`46f925a19`) in local Chrome before coding.

- **Shared kit (`ui.focusKeeper` in `src/ph_composer/html/dom.js`, exported via `workspace.js`):**
  chosen for K1, K2, K3, and K4. Both DOM replacement (`replaceChildren`) and transient `disabled = true`
  while a host request runs (including Chromium's deferred blur fixup) share one small, feature-agnostic
  keeper that tracks focus inside a root by live node or `data-focus-key`, cancels if `focusin` moves to
  another control, restores enabled replacements immediately, and falls back to a caller-declared sensible
  control when the activated control intentionally disappears.
- **View hook (`features/zones/faces_view.js`):** chosen for K5. The shared `table.js` already restores
  focus for surviving rows and exposes `options.painted()`; handling `"Show all"` in `faces_view.js` moves
  focus to the first newly revealed visible Face row without adding pagination knowledge to `table.js` or
  `focusKeeper`.
- **Live-region announcements:** K6 adds `.phc-sr-only` in `base.css` (synced in
  `ph-composer/ph-composer-design-system#11`) with a polite `role="status"` region in `view_controls.js`;
  K7 adds an always-exposed polite `role="status"` region (`countStatus`) in `library/sidebar.js` so
  delayed catalog first pages still announce.

## SketchUp keyboard verification (2027-01-01)

Verified once with real macOS keyboard events in SketchUp `27.0.300` (Ruby `3.4.9`, PH-Composer `0.2.0a6`,
installed build `8d01b9fd1a13`, commit `547d75a27093`, package SHA-256
`1689c5741399e72b82849a1972f35477c68ef707eca05c35b5f1c82bf1615cf7`) on a synthetic mixed-use Model plus a
60-face unclassified Zone (disposable, not kept). Setup and DOM readback used the development bridge; every
trigger used real macOS keyboard events (Tab, Return, Escape, letter keys, Backspace, native Save dialog).

| Row | Observed in SketchUp `27.0.300` |
| --- | --- |
| Tab sanity | Real Tab moved focus inside `UI::HtmlDialog` from `Assemblies` to `Window Types`. |
| K1 | Cancelled native Save dialog (Escape) returned focus to `Export HBJSON…`; real HBJSON export (`100,027` bytes) moved focus to `Cancel export` while running and returned to `Export HBJSON…` on completion. |
| K2 | Assembly Builder `Zoom in` kept focus; `More drawing actions` → `Flip orientation` flipped orientation and returned focus to `More drawing actions`; Layer tools gear (`lyr_MixedUse0004`) → `Exterior face air barrier` returned focus to the Layer gear. |
| K3 | `Placement anchor` → `Head right` while placing returned focus to `Placement anchor: Head right`; `Stop placing` moved focus to `Place`; starting from Schedule (`Place Apt South 1.5x1.5`) and stopping returned focus to `Place Apt South 1.5x1.5`. |
| K4 | Real host refusal with SketchUp `RotateTool` active showed the refusal notice and returned focus to `+ New Assembly`. |
| K5 | Under descending Gross area sort, activating `Show all` on 60 unclassified Faces moved focus to the first newly revealed Face row (`["Face",[48881,49322],[49933]]`, absent from the 51 pre-expansion visible rows). |
| K6 | Assemblies sort toggle announced `"Ordered by Name, descending."` then `"Ordered by Name, ascending."`; Zones `Name` column menu `Sort Z to A` announced `"Ordered by Name, descending."`. |
| K7 | Frame Library sidebar `.phc-sr-only[role="status"]` stayed exposed (`"1 shown · 1 in this file"`), updated on real keystrokes (`"0 shown · 1 in this file"`), and restored on Backspace (`"1 shown · 1 in this file"`). |

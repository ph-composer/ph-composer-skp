# Panel keyboard focus and announcements

DATE: 2026-10-03
STATUS: Implemented offline (Stages 01–03); SketchUp keyboard check owed.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#1008](https://github.com/ph-composer/ph-composer-skp/issues/1008)

The [UI and UX refinement](../../../archive/ui-ux-refinement/STATUS.md) pass noted places where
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

Next step: run the keyboard-only check once in SketchUp and close [#1008](https://github.com/ph-composer/ph-composer-skp/issues/1008).

# Panel keyboard focus and announcements

DATE: 2026-10-03
STATUS: Requested. Carried from the archived UI and UX refinement packet; none reproduced under a
test yet.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#1008](https://github.com/ph-composer/ph-composer-skp/issues/1008)

The [UI and UX refinement](../../../archive/ui-ux-refinement/STATUS.md) pass noted places where
keyboard focus falls to the page after an action, and two where a screen reader is told nothing.
A pointer user sees no fault in any of them. They are gathered here because most share one cause:
a surface that rebuilds its markup on every repaint and so drops the focused element.

| ID | Where | What happens |
| --- | --- | --- |
| K1 | Export header | The tab is rebuilt on every repaint, so the export buttons and Cancel export lose focus |
| K2 | Assembly Builder | Partly fixed by [PR #893](https://github.com/ph-composer/ph-composer-skp/pull/893): an unchanged Assembly is no longer rebuilt, and a selected or new Segment gets focus back. After a toolbar action that changes the Assembly, the pressed button still loses it |
| K3 | Window Types, anchor bubble | After an anchor choice re-arms a placing tool, focus falls to the page |
| K4 | Assemblies, "+ New Assembly" | After a refused New Assembly, focus is not returned to the button |
| K5 | Zones / Geometry, "Show all" | Focus drops to the page |
| K6 | Inventory sort toggle | The state change is not announced to a screen reader |
| K7 | Library | A surface that is not a kit `Inventory` shows, and so announces, no count |

Checked against `main` at `829173a8` on 2026-12-27. The issue names the code behind each row.

Next step: decide whether K1 and K2 are fixed in the kit (a repaint that keeps or restores the
focused control) or per surface. A kit-level answer likely closes K3 to K5 as well. Load the
ui-polish and architecture-review skills before designing it.

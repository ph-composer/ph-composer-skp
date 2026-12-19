# Panel performance stages

DATE: 2026-12-18
STATUS: In progress
AUTHOR: Codex
ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/898

| Stage | Scope and acceptance | State |
| --- | --- | --- |
| 1 | H1, H7. Skip hidden Windows Schedule and Mechanical tables. Paint visible inventory once per message. | Merged to main in [#905](https://github.com/ph-composer/ph-composer-skp/pull/905). 88 focused JS tests passed. Windows, Mechanical, Piping and Ducting preview checks passed. |
| 2 | H2, H4. No Face measurements on Attached Zone edits or unrelated Space label scans. | Merged to main in [#906](https://github.com/ph-composer/ph-composer-skp/pull/906). 322 focused Ruby tests passed. |
| 3 | H3, H5, H6. Scope equipment, product, settings and no-effect invalidation. | Merged to main in [#907](https://github.com/ph-composer/ph-composer-skp/pull/907). 1,749 focused Ruby tests passed, one private climate corpus test skipped. |
| 4 | M1–M6. Share projections and splice stable record rows. | Implemented on branch. 379 focused Ruby tests, 78 JS tests and seven preview checks passed. |
| 5 | M7–M10. Reuse Library, table and Type projections. | Implemented on branch. 43 focused JS tests and nine preview scripts passed. |
| 6 | L1–L7. Address measured costs and document remaining profiling. | Planned |

Stage 1 also restores viewport Convert review delivery. The existing Windows check timed out
on main at 53c0683e because the unopened pane skipped its pending review. The same check
passed with the conditional hidden-pane render. Native SketchUp acceptance remains untested.

Stage 2 measured 23 sections, zero Face measurements and zero enclosed volume calculations
on the two-Zone Attached Zone edit. Labels and selection totals share one scan per rebuild.
Assembly, Material, Frame and Pump edits trigger no Space label scans. Stage 3 removes
the remaining Pump edit scan through Mechanical.

Stage 3 on the same fixture read 17 sections for a Pump rename with zero heat pump plans
and zero Space scans. An unused Frame rename read 17 sections with zero Window thermal
calculations, Face measurements and Unit scans. Project Details, Site, Zone classification
and Window defaults read 16, 18, 18 and 20 sections respectively. Unchanged and stale
Assembly edits each read 15 sections. A no-op following Undo read all 67. Tests also
cover updated Zone suggestions, file scope and native copies with the SketchUp double.
Native SketchUp acceptance remains untested.

Stage 4 measured two Faces once each and one walk each for Piping, Ducting and Thermal
Bridges on a cold snapshot after Undo. The warm snapshot repeated none of that work.
An unused Material rename ran zero Assembly thermal previews. Changing conductivity
recomputed just the Assembly using that Material. One Face inventory serves the table
and active Assembly usage. Discovery retains 67 names. The panel sends 66 outcomes and
resolves the usage name to the active Face inventory. A Pump rename sent one
record and reconstructed the full snapshot. Schedule creation read occupancy and room
geometry once each. The hidden Equipment Set settled a device query without painting
its grid. Native SketchUp acceptance remains untested.

Stage 4 review found one stale enabled flag after a device save. The browser check
reproduced the disabled Rename action, then passed after both Add and Edit with all
four record controls enabled. The two-version fixture also matched all five warm
line inventories against live queries without walking Edges again.

The API comparison caught the removed usage name. Using the file-wide usage query
instead measured inactive versions during edits. The final alias preserves the original
active scope and payload. The two-version test measured only the six active Faces before
and after an assignment change. A reducer test covers splices, refusals and session changes.

Stage 5 measured one Frame list rebuild over three identical refreshes and no rebuild
for a change in catalog age. Library paints one visible table per message and settles
a hidden request without painting a table. Filtering 20 Frames retained the draft
without per-row draft scans or a grid DOM query. With 80 Types, the editor reused its
Type list on an unrelated result. Changing an unused Frame left the canvas intact,
while an assigned Frame width change redrew it once. The table icon work in #895
remains separate. Native SketchUp acceptance remains untested.

# Panel performance stages

DATE: 2026-12-18
STATUS: In progress
AUTHOR: Codex
ISSUE: https://github.com/ph-composer/ph-composer-skp/issues/898

| Stage | Scope and acceptance | State |
| --- | --- | --- |
| 1 | H1, H7. Skip hidden Windows Schedule and Mechanical tables. Paint visible inventory once per message. | Implemented on branch. 88 focused JS tests passed. Windows, Mechanical, Piping and Ducting preview checks passed. |
| 2 | H2, H4. No Face measurements on Attached Zone edits or unrelated Space label scans. | Implemented on branch. 322 focused Ruby tests passed. |
| 3 | H3, H5, H6. Scope equipment, product, settings and no-effect invalidation. | Planned |
| 4 | M1–M6. Share projections and splice stable record rows. | Planned |
| 5 | M7–M10. Reuse Library, table and Type projections. | Planned |
| 6 | L1–L7. Address measured costs and document remaining profiling. | Planned |

Stage 1 also restores viewport Convert review delivery. The existing Windows check timed out
on main at 53c0683e because the unopened pane skipped its pending review. The same check
passed with the conditional hidden-pane render. Native SketchUp acceptance remains untested.

Stage 2 measured 23 sections, zero Face measurements and zero enclosed volume calculations
on the two-Zone Attached Zone edit. Labels and selection totals share one scan per rebuild.
Assembly, Material, Frame and Pump edits trigger no Space label scans. The Pump edit still
runs one `spaces.all` scan through Mechanical, tracked in Stage 3. Native SketchUp remains untested.

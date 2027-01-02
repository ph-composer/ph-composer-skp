# Assembly Builder after the performance changes

On 2027-01-01 the drawing, dimensions, Material and U-values followed the Model in SketchUp 2026.
One accessible name stayed stale after a move. This `AE06` run for
[#1016](https://github.com/ph-composer/ph-composer-skp/issues/1016) records a failure for
[#1127](https://github.com/ph-composer/ph-composer-skp/issues/1127).
The [packet](../../archive/assembly-editor-performance/STATUS.md) retains the offline benchmarks.

## Run

SketchUp 26.1.188 on macOS 26.7.1, Ruby 3.2.2, PH-Composer 0.2.0a6 build `722f935f86ef`
from `4e0a9875b606`. The installed files matched the RBZ
(`c9e7c9368dac6ee89b2fa1cff55d28694b9e7c2cc13151149e6dc9aa9d97d949`).
The ledger baseline was captured on the evidence branch at `b3726edb` with the new case
declared locally. Shipped sources and host tools matched the installed source commit.
The saved synthetic fixture reopened at the Model root with Select active, 40 Zones, 240 Faces
and 12 Window Units. The run used the geometry and Window helpers in
[versions_fixture.rb](../../../tools/hostkit/versions_fixture.rb) and the
[Assembly walkthrough](../../../tools/examples/authoring/assemblies_walkthrough.rb).

The development bridge drove the installed HtmlDialog controls with DOM events, including edge
hover, dimension entry and Move outward. Both timed Use clicks came from macOS app control.
A read-only callback returned the rendered SVG, hit labels, selection and text. Native captures checked assignment in the first run and the mirrored drawing in the repeat. Readbacks compared IDs, position,
dimensions, missing Material hatching and both rounded U-values with the public Assembly record.
This checks the performance changes only. It does not repeat drag handling or the full Phase 2 case.

## Builder and native history

All widths and thicknesses are in mm. U-values are in W/(m² K), with films first.

| Action | Mixed Layer widths in drawing order | U with films | Construction U |
| --- | --- | --- | --- |
| Select insulation in Layer 2 | 850, 150 | 0.251 | 0.262 |
| Insert to its right | 850, 500, 150 | withheld | withheld |
| Assign framing to the new segment | 850, 500, 150 | 0.318 | 0.336 |
| Resize framing | 850, 250, 150 | 0.292 | 0.307 |
| Mirror Layer-Segments | 150, 250, 850 | 0.292 | 0.307 |
| Mirror again | 850, 250, 150 | 0.292 | 0.307 |
| Move mixed Layer outward to position 1 | 850, 250, 150 | 0.292 | 0.307 |
| Delete the middle segment | 850, 150 | 0.251 | 0.262 |
| Edit insulation from a separate API client with the Builder open | 600, 150 | 0.263 | 0.275 |
| Assign to two Faces, rename and increase thickness from 140 to 180 | 600, 150 | 0.222 | 0.231 |
| Insert an unassigned segment | 600, 500, 150 | withheld | withheld |
| Assign framing | 600, 500, 150 | 0.29 | 0.305 |

Mirror reversed the existing segment IDs within the mixed Layer. Move outward changed the Layer order.
Selection left revision 1 and the saved Model unchanged. An initial insert while
the panel was occluded did not publish before the read deadline. We undid it and verified the visible
baseline at revision 3. Each of the thirteen edits then had one native `Sketchup.undo` and one
`Sketchup.redo`, ending at revision 42. Comparisons waited for the matching panel revision. The two Face
references changed from resolved to absent and back on assignment Undo and Redo.

After the move, the first thickness button said “Layer 1 thickness”. Its input still announced
“Layer 2 thickness” even after editing to 180 mm. The correct Layer ID received the change.

## Returning to previously opened panes

At revisions 39 and 42, Zones / Geometry showed “AE-06 hosted wall” on both assigned Faces.
The panel and public choices agreed on 232 mm total thickness. The Window Schedule matched
all 12 entity paths. Each 36 m² wall had six Units, 9 m² glazed and 27 m² net opaque.
Export preflight requests 14 and 17 matched independent API reads by finding code and count.
Filling the segment removed one unassigned segment and two incomplete construction findings
(298 to 295 total). The 166 unrelated unassigned Faces remained. No export file was produced.

## Click timing

Each run used one trusted Material Library Use click per condition, visible 1280 × 820 panel in SI.
From the click event timestamp to the first animation frame with a newer revision, framing
on the selected chip and no missing Material hatch, then to the following frame, the readings
in the ledger run were 45.2 and 58.2 ms before Face assignment, and 73.1 and 84.2 ms with two
assigned Faces. The earlier run without Mirror gave 40.8 and 53.2 ms, then 81.8 and 91.2 ms.
These are rendering opportunities. The samples do not measure physical display latency or
establish a speedup. The assigned and unassigned walls differed in dimensions.

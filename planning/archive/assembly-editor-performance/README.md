# Assembly Editor performance

DATE: 2026-12-18
STATUS: Complete. [SketchUp results](../../native-acceptance/evidence/assembly-builder-2027-01-01.md) include one separately tracked defect.
AUTHOR: Ed May, BLDGTYP, with Antigravity
ISSUE: [#1016](https://github.com/ph-composer/ph-composer-skp/issues/1016) for the SketchUp check; [#891](https://github.com/ph-composer/ph-composer-skp/issues/891) for the work, closed

## Defect

Every interaction in the Assembly Editor (selecting a Layer-Segment, adding or deleting a Layer-Segment,
changing a dimension, assigning a Material, hovering) feels sluggish. Profiling identified four
compounding causes:

1. **Hidden-tab renders (`panel.js`)**: Every `panel.repaint()`, `panel.delta`, and `action.result`
   re-renders all registered panel sections across hidden tabs (94% of `panel.repaint()` cost on the
   `dense` fixture with 12 Zones / 96 Faces).
2. **Material Library sidebar double-render and unmemoized rebuild (`library/sidebar.js`,
   `library/rows.js`, `features/assemblies/section.js`)**: `Sidebar#refresh()` calls `updateRows()`
   (which calls `renderList()`) and then calls `renderList()` a second time unconditionally; `section.js`
   also re-renders the hidden Assemblies inventory table on every update while the Builder is open.
3. **Full Builder DOM teardown on selection and `action.result` (`features/assemblies/{editor,canvas,inspector,stage}.js`)**:
   Selecting a Layer-Segment or receiving `action.result` tears down and rebuilds the entire header,
   toolbar, stage, SVG, and dimension lines, and `mousemove` scans `layout.segments` with allocations
   on every pixel.
4. **Full 67-section snapshot rebuild after every pure Assembly edit (`session/`, `shell/`,
   `features/assemblies/`)**: Record-only edits bump `:model`, forcing every `:model` snapshot section
   (Zones, Faces, Spaces, Windows, Programs, Mechanical) to re-read. In addition, `Snapshot.materials`
   is O(M × A × L × S) and `Thermal.preview` calls `preview_flags` twice.

## Packet contents

- [PLAN.md](PLAN.md) — Stage breakdown (`AE-01` to `AE-04`) and verification gates
- [STATUS.md](STATUS.md) — Live stage ledger and benchmark results

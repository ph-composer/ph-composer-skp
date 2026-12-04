# Native Rhino shell handoff

December 4, 2026. [Issue #623](https://github.com/ph-composer/ph-composer-skp/issues/623).
Rhino 8.38.26323.17002 with Python 3.9.10. SketchUp 26.1.188 on macOS 26.7.1,
with PH-Composer build `952104c7fd4a` from `62dbc25c16ee`. The installed
package matched all 889 RBZ entries.

The Rhino fixture uses millimetres. It contains a five-sided footprint and a
rectangular footprint with a shared wall. Both shells run from -1,500 mm to
1,500 mm. Their walls have a horizontal seam at grade, with the same two
subdivisions on both sides of the shared wall. Both Breps report outward solid
orientation, with 12 and 10 faces respectively.

| Route | SketchUp observation |
| --- | --- |
| Direct SKP with planar polygons | 20 loose Faces, 38 loose Edges, zero Groups. |
| Direct SKP without planar polygons | 46 loose Faces, 62 loose Edges, zero Groups. |
| JSON handoff | Two solid Groups, 12 and 10 Faces, native volumes 54.72 and 48.0 m³. |
| Make Zone, Auto Classify and Solve | Nine Ground, nine Outdoors, and four Surface Faces. The four Surface Faces form two current reciprocal pairs. |
| Save and reopen in a fresh process | Identical Group volumes, GUIDs, all 22 source Face IDs, and paired Face references. |

For each Face, the importer readback matched its source vertex coordinates
to eight decimal places in metres and its outward winding. A duplicate
import was refused with the reopened Model unmodified. The Rhino exporter
refused an open Brep before writing JSON and preserved the bytes of an
existing destination when asked to export to it again.

The focused Ruby parser suite passed on 2.7.2 and 3.2.2 with five tests and
28 assertions each. [Handoff procedure](../../../docs/RHINO_HANDOFF.md).

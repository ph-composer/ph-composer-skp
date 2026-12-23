# CAD underlays: what it does

DATE: 2026-12-16
STATUS: Implemented. The CU02 investigation closed with [#912](https://github.com/ph-composer/ph-composer-skp/issues/912). Excluding CAD by tag follows in [#949](https://github.com/ph-composer/ph-composer-skp/issues/949). See [stage results](README.md#stages).
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#798](https://github.com/ph-composer/ph-composer-skp/issues/798)

## The job

A consultant has cleaned plans, elevations and sections as DXF or DWG, one drawing per file. They want each at the right
size and place in 3D, so they can draw Zones on it, and to know that the plans and elevations agree. Today SketchUp's
import puts every file near the origin as a component, and the rest is done by hand or by script.

## Kinds

| Kind | Stands | Placed by |
| --- | --- | --- |
| Plan | Flat, at a height | Two points and a height |
| Elevation or section | Upright, on a plane through two points | Two points at one height, and that height |

The height is typed. A PH-Composer Level is a name for grouping Zones and holds no height. The field remembers the last
one used.

## Screen: CAD underlays

A dialog opened by an icon button in the Zones page header, and by **Extensions > PH-Composer > CAD Underlays…**. It works
with no Zone in the Model.

1. **List**: one row per underlay, with its name, kind, height, scale and grid result. Row actions: **Show** or **Hide**
   (its tag), **Locate**, **Place again**, **Rename**, **Remove**.
2. **Import drawing…** opens the native file picker for one DXF or DWG. SketchUp reads the file. While it runs the dialog
   says "SketchUp is reading the drawing."
3. The drawing first lies flat at the origin, as drawn, and the place step opens.

### Place step

1. **Kind**: Plan, or Elevation or section.
2. **Pick two points** on the drawing, such as two grid crossings. The tool snaps to its endpoints and shows 1 and 2.
   For an elevation or section, both must be at one height in the drawing, such as two grid lines on one floor line.
3. **Where they go**, one of:
   - **Match in the Model**: pick the same two points in the Model, usually on a placed plan. An elevation also takes the
     height of its two points.
   - **Type it**: X, Y and height of point 1, and the true distance from 1 to 2. Direction is **As drawn**, or an angle
     from the red axis. An upright drawing always needs the angle.
4. **Scale**, shown before placing: "1 to 1", or "Drawn in inches, read as feet. Scale 12." See the table below.
5. **Place** writes everything in one Undo step, locks the Group and closes the step. **Cancel** removes the drawing.

The first drawing of a project is usually typed and the rest matched to it.

| The two points give a scale | Used | Said |
| --- | --- | --- |
| Within 0.1% of 1 | Exactly 1 | "1 to 1" |
| Within 0.1% of a unit slip: 12, 25.4, 304.8, 1000, 39.37, 3.2808, 10, or one over any | Exactly that | Which units were mixed up, where the number tells |
| Anything else | As measured | Amber: "This drawing is scaled by 1.013. Check the two points." |

Point 2 then lands within a hair of its target. The row says how far off it is when that is over 1.6 mm (1/16 in).

### Which way an upright drawing faces

It reads the right way round for someone standing in front of it: the drawing's left-to-right runs from its left point to
its right one, whichever was picked first. Matching points in the wrong order turns it to face the other way, never into a
mirror image. Amber when an elevation's two points are not level within 0.5%.

## What an underlay is

- One Group at the Model root, outside every Building Version, so all versions share it and none copies it.
- Locked. SketchUp still snaps to it.
- On a tag of its own, named after the drawing, in a tag folder **CAD Underlays**. The file's own layers are dropped.
- Edges only. Faces and text made by the import are removed, so the Classify and Place tools never land on one.
- Marked as an underlay. Make Zone, Set as Shading and the Place tool refuse it. It is never read for Zones, Spaces, areas,
  piping, shading or export, whatever is drawn in it.

**Remove** erases the Group, and its tag when nothing else uses it, in one Undo step.

A drawing imported by hand, or by a script, stays what it is. Selecting a root Group that holds only edges and choosing
**Mark as underlay** in the dialog locks, tags and marks it where it stands.

## Grid check

**Grid** in the dialog holds the project's own reference lines, kept in the Model:

- **Grid lines**: a label and two points in plan, picked on a placed plan or typed.
- **Height lines**: a label and a height.

**Check** reads every underlay. For each line it looks for the longest run of drawn edges within 0.5° of it and within
300 mm (12 in), and gives the distance between them.

| Underlay | Grid lines | Height lines |
| --- | --- | --- |
| Plan | All | None |
| Elevation or section | Those that cross its plane, as upright lines | All, as level lines |

| Result | When |
| --- | --- |
| Agrees | Within 1.6 mm (1/16 in) |
| Off by 24 mm | Further than that. **Locate** shows both lines |
| No line found | Nothing near. The grid line may not be drawn there |

The row shows the worst result. The check never moves a drawing. It goes out of date when a drawing or the grid changes,
and the row then says "Check again".

## Agent access

The same steps are actions and queries ([PLAN.md](PLAN.md), "Operations"). An agent reads a drawing's edges and the grid,
gives the two points as numbers, and needs a file location the user approved.

## Out of scope

- Cleaning a drawing: removing furniture or hatches, or splitting a sheet that holds two drawings.
- PDF and image underlays.
- Finding grid lines by their text, and tracing Zones from a drawing.
- Updating a placed drawing from a newer file. Import the new file and match it to the old one.
- Windows. The importer is the same, but nothing here is measured there.

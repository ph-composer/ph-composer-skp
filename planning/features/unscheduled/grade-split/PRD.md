# Split walls at grade: what it does

DATE: 2026-12-16
STATUS: Scoped
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#792](https://github.com/ph-composer/ph-composer-skp/issues/792)

## The job

A building on a sloped site has basement walls that are part Ground and part Outdoors. Make Zone classifies each
Face whole, so they all read Outdoors. Today the consultant draws a line on every wall, repairs the copied Face ids
one wall at a time, then classifies each piece. They want to give the grade once and get the walls right.

## The grade

| Choice | What the user gives | Use |
| --- | --- | --- |
| Height | One number, measured on the SketchUp blue axis from the origin | Flat site |
| Drawn surface | Faces, Groups or components they selected: one sloped Face, several, or a SketchUp terrain | Sloped or stepped site |

A drawn surface is finished grade. It sits outside every Zone, ideally in its own Group, and must reach every wall it
applies to. It may run straight through the building. Steps are allowed: at a step the line runs straight up or down.
A window well or a stair pit is drawn as a step down in the surface.

The grade is saved in the Model, so the next run starts from it. A surface outside the Building Versions serves them
all. One drawn inside a version serves that version, and another version asks for a new selection.

## Which walls

Every Face of type Wall whose boundary is Outdoors or Ground, in the checked Zones, or in every Zone when none is
checked. Surface, To neighbour and Attached zone walls are never touched. Faces with no classification are counted
in the summary and skipped. Only the active Building Version is read and written. A Locked one refuses the run.

| The wall is | Result |
| --- | --- |
| Crossed by the grade | Cut. Below is Ground, above is Outdoors |
| Wholly below | Ground |
| Wholly above | Outdoors |
| Left out by the user | Outdoors, whole |

A piece must be at least 0.01 m² and 10 mm wide, as for Solve. A smaller one is not cut off; it stays with its
neighbour. A curved wall is many flat Faces, and each is cut; their lines meet at the shared edges. A wall with
steps or gables may give several pieces.

### What each piece keeps

Both pieces keep the wall's Face type, Assembly, `user_data` and extension data. If the Assembly's exterior
condition does not match the piece, the Geometry view shows the warning it shows today.

Windows stay where they are, on the piece above grade. A Thermal Bridge on an edge the line crosses stays on both
halves, with the same total length.

### Walls left whole

These are listed with the reason and **Locate**, and the rest go ahead.

| Reason shown | What to do |
| --- | --- |
| A window or other glued component reaches below grade | Draw the window well into the surface, or leave the wall out |
| This wall touches another Zone | Run Solve first |
| The surface does not reach this wall | Extend the surface |
| The surface has two heights at this wall | Remove the overlap |
| This wall leans, and the grade is a drawn surface | Use a height, or draw the line by hand |
| The grade crosses a hole in this wall | Draw the line by hand |
| The zone is locked, or shares its Faces with a copy | Unlock it, or make it independent |

## Screen: Split walls at grade

Opened from a new icon button in the Zones page header. A form dialog, using the kit's existing parts.

1. **Grade**: Height or Drawn surface. Height is a length field. Drawn surface has **Use selection** and names what
   is held, for example "3 Faces" or "Terrain". The last grade is filled in.
2. **Zones**: "All 27 Zones" or "5 checked Zones".
3. **Summary**, worked out again after each change:
   - "14 walls will be cut. 22 are wholly Ground. 61 are wholly Outdoors. 9 change boundary."
   - "Ground wall area 184.2 m²."
   - "3 Floors are below grade and Outdoors." with **Locate**. They are not changed.
4. **Left whole**: the list above.
5. **Left out**: walls the user exempted, each with a remove icon. **Leave out selected walls** adds the walls
   selected in SketchUp. The choice is saved on the Face.
6. **Cancel** and **Split walls**. With nothing to change the button is disabled: "Every wall already matches this
   grade."

While the dialog is open the grade line shows in the viewport on each wall: solid where it will cut, dashed on a wall
left whole. Nothing in the Model changes until **Split walls**.

After a split the notice reads "Split 14 walls." with **Select Ground walls**, so an Assembly for the basement wall
can be assigned next. One Undo puts everything back.

## Run again

The user changes the height or the surface and runs it again. Where pieces from the last run still meet, they are
joined and cut at the new line. The piece above keeps the Face id, Assembly and data the old piece above had, and
the same below. A wall that no longer crosses the grade becomes one Face again.

Pieces are joined only while both are still Outdoors or Ground walls. If a Thermal Bridge is assigned to the old
grade line itself, the wall is left whole with "Clear the Thermal Bridge on the old grade line first."

Leaving out a wall that was cut joins it too, and sets it to Outdoors.

## Agent access

- `ph_composer.zones.grade.get`: the saved grade.
- `ph_composer.zones.grade.plan`: for a grade and Zones, the summary and a page of walls, each with its result, its
  areas, its line and its reason when left whole. Reads only.
- `ph_composer.zones.grade.split`: the same inputs, plus walls to leave out or take back. One call, one Undo step.

## Out of scope

- Floors and roofs. A slab's boundary is set with Classify.
- Reading grade from a CAD file, or drawing a surface from spot heights.
- Offering an Assembly for the part below grade in the dialog.
- Zone Ground depth, which stays a hint for Suggest classification.

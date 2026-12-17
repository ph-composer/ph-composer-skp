# Split walls at grade: decisions

DATE: 2026-12-16
STATUS: Taken for Ed under his go of 2026-12-16. Each row is open to his veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#792](https://github.com/ph-composer/ph-composer-skp/issues/792)

| Id | Decision | Rejected | Why |
| --- | --- | --- | --- |
| GS-D1 | A flat height and a drawn surface, both from the first build | Height first, surface later | The issue is a sloped site, where a height is wrong on every wall. Both become one thing in the code: a height at each point in plan |
| GS-D2 | The user selects the surface they drew. Any Faces, Groups or components, a terrain included | Spot heights at corners; lines drawn on the walls | Consultants already have or can draw the surface. Lines on walls are what they do now |
| GS-D3 | One action over the whole building, one Undo step. A wall that cannot be cut is left whole and listed | Refusing the whole run; one call per wall | One bad wall should not stop a hundred good ones, and a silent skip would hide a wrong heat loss |
| GS-D4 | The action lives in Zones | A new feature | Only Zones writes Face records, stamps and native cuts. A new feature would need all three opened up |
| GS-D5 | On a first cut, the piece that keeps the native id keeps the Face id; every other piece gets an id planned in the preview | Calling `repair_split_face` after | It is the existing rule for cuts PH-Composer makes ([contract](../../../../context/CONTRACTS.md#zones-geometry-rules)) and needs no repair |
| GS-D6 | Both pieces keep the wall's Assembly | Clearing it below grade; asking for a second Assembly | A split copies the source's data today. The mismatch warning already says when it is wrong. **Select Ground walls** makes the next assignment one step |
| GS-D7 | A wall with a window reaching below grade is left whole | Cutting around the window; making the window's piece Ground | A Ground Face cannot host a Window. The size of a well is the designer's, so the user draws it in the surface and the line then goes under the window |
| GS-D8 | A wall that still touches another Zone is left whole until Solve has run | Cutting it | It may be an interior wall. Solve would have to pair the pieces, and could leave slivers |
| GS-D9 | The exemption is saved on the Face | A choice for one run only | The areaway is still there when the grade changes |
| GS-D10 | An areaway on part of a wall is drawn into the surface. The exemption is for a whole wall | A start and end along the wall | One way to say where the ground is |
| GS-D11 | Piece limits are Solve's: 0.01 m² and 10 mm. The line is simplified to 10 mm | Larger limits | Two cutters with one set of limits. A terrain can have a point every few centimetres |
| GS-D12 | Running again joins the old pieces and cuts at the new line. Ids follow the side, not the native id | Cutting the pieces again and keeping the old line | The user may have given the two sides different Assemblies, and those must stay above and below. Old lines would pile up |
| GS-D13 | Nothing is stored for the foundation interface | A mean depth on the Zone | Its depth is Ground Wall area over exposed perimeter (FI-D7). Cut walls make that area right. A left-out wall is Outdoors and counts as zero. Its floor-edge step already takes a wall split in two above one floor edge |
| GS-D14 | Floors below grade are reported, not changed | Setting them to Ground | The issue asks for walls. A floor over an open crawlspace can be below grade and Outdoors |
| GS-D15 | The grade is one setting on the Model, and the surface may be at the Model root or in the active Building Version | One setting per version; the root only | Versions share a site, so the root is the usual place. But a version is open for drawing after a switch, so a new surface lands in it. Shading follows the same rule (`Scope#check_site_path!`) |
| GS-D16 | A leaning wall is cut by a height only | Cutting it by a surface | The line on a leaning wall is not the surface height above its base. It is rare below grade |
| GS-D17 | Zones puts each glued component back on the right piece itself | A step from the Windows feature | Glue is geometry on the Face being cut. No Window record changes |

## Not settled

SketchUp was not available for this plan. Each item has a choice and the row that can overturn it.

| Unknown | Choice now | If the row fails |
| --- | --- | --- |
| Drawing a many-sided outline on a Face that has glued components (GS01, GS02) | Draw the part below as a Face, as Solve does | Draw the line itself. One straight line across a Face is measured |
| Setting glue again in the same operation as the cut (GS02) | Set it right after the cut | Walls with glued components are left whole and listed |
| Which record survives when the line between two pieces is erased (GS05) | Do not rely on it. Every record is written again from the plan | Cut the old pieces again and keep the old line |

## Changes made while building GS-01 (2026-12-17)

Taken by the GS-01 stage under the same go, each open to Ed's veto.

| Id | Change | Why |
| --- | --- | --- |
| GS-D18 | A piece is too small when its area is under 0.01 m², or when it is under 10 mm wide along the wall or under 10 mm thick at its thickest. `PolygonOverlay.narrower_than?` is not used | That check also counts any edge under 10 mm. A large piece whose line meets a wall's end a few millimetres from its corner would change side whole, and a wall half below grade would read wholly Outdoors |
| GS-D19 | The lock, glued-component and touching-Zone checks apply only to a wall the split would change. A wall that already matches the grade is reported with its result and `changes` false | A wall the split does not write cannot be stopped by them, and listing it under "Left whole" would ask the user to fix something that needs no fixing |
| GS-D20 | `grade.plan` reads in a Locked version. Its walls are left whole with `target.locked`; the split (GS-02) refuses the call. A surface in the active version is read whatever its lock | The plan reads only. A lock stops writes |
| GS-D21 | A row's `reason` is `{ code, message }`, the message saying what to do, as the PRD's "Walls left whole" table does | The dialog and an agent show the same words; the code is for logic |
| GS-D22 | `floors_below` lists the first 50 Floors, with `floors_below_total` | The summary is outside the paged list, and a reply is bounded |
| GS-D23 | The SketchUp read of a selected surface is its own file, `grade/selected_surface.rb` | `surface.rb` stays pure, as `wall_line.rb` and `pieces.rb` are |
| GS-D24 | `grade.line_assigned` is registered by GS-03, which is the first stage to raise it | A code no operation can answer would be listed in the API reference with nothing behind it |
| GS-D25 | No box prefilter on walls. On a synthetic 200-Zone model in the offline stub, `grade.plan` took 0.24 s for a height and 0.57 s for a 5,000-triangle terrain | Both are under the plan's 1 s. The host timing is owed as row GS00 |
| GS-D26 | New host row GS00 for GS-01: a holed terrain Face, triangulated by the host, and the timing on the 200-Zone file | The stub fans a Face's outer loop, so a holed or concave surface is not tested offline; GS01 to GS07 stay as planned |
| GS-D27 | A glued component counts on every wall whose plane passes through its box and whose outline meets it, not only on the Face it is glued to | After a native split a component stays glued to the original Face (host behaviour, "Components, glue and edge attributes"), and hand-split walls are the starting state of this issue |

## Changes made while building GS-02 (2026-12-17)

Taken by the GS-02 stage under the same go, each open to Ed's veto.

| Id | Change | Why |
| --- | --- | --- |
| GS-D28 | `FaceSplit` gains only `allow_glued:` and `tracing`. Its outline direction is not edited: since #787 it draws each stretch of an outline once with `add_line` (`CutLines`) and calls `find_faces` only for islands, so there is no `oriented_local_points` left. The split hands it every loop of each piece below the line | The plan predates #787. Drawing lines is the measured way to cut a Face more than once; `add_face` leaves twin Faces |
| GS-D29 | Extension data a cut cannot copy to a new piece is a reason the wall is left whole, with the code the copy refuses with (`copy.rule_missing`, `extension.*` or `reference.invalid`). `grade.plan` tries the copy too, so the dialog's list and the split's agree | The plan's test list says such a wall is left whole. Reading it in the plan keeps the dialog's list and the split's the same |
| GS-D30 | A run that changes no wall writes nothing, the saved grade included, and adds no Undo step | "Nothing to change adds no Undo step." A grade that cuts nothing has nothing to come back to |
| GS-D31 | Each glued component on a cut wall goes to the piece above that holds the middle of its box, chosen at preview and checked unmoved after the glue. One whose middle lies on no piece above keeps its glue | A component reaching below the line has already left the wall whole, so the piece above is the only candidate. Choosing at preview makes the step's result checkable |
| GS-D32 | `expected_grade` is optional; given, a different saved grade refuses with `target.changed` | A script that never read the grade has nothing to compare; the dialog has |
| GS-D33 | A wall wholly Ground or Outdoors keeps the `cut_id` of an earlier cut; a piece of an earlier cut is cut as it stands | Joining pieces is GS-03's; until then nothing reads `cut_id` |
| GS-D34 | GS-02 merges on its offline checks, with host rows GS01 to GS04 owed to one sitting | The conductor's brief for this stage, which overrides the README's "Needs SketchUp to merge" for it |
| GS-D35 | The host recipe (`tools/examples/authoring/grade_walkthrough.rb`) glues components that cut an opening, not Window records, and tags the corner Edge with a neutral dictionary | Glue and edge dictionaries are what the host decides; a Window record or a Thermal Bridge record needs its Types and adds nothing to what the rows measure |
| GS-D36 | The offline stub's `add_line` splits an Edge a fixture planted where a drawn line ends on it, both halves carrying its dictionary | The host does this (T01, "Components, glue and edge attributes"); without it the Thermal Bridge test would pass whatever the split did |
| GS-D37 | A component glued to a cut wall whose box middle lies on no piece above leaves the wall whole as `grade.component_below`. GS-01's box test no longer raises on a box no wider than the tolerance in the wall's plane, such as a flat component seen edge on from the wall it stands across | The split could not say which piece hosts it, and the host would leave it on the original Face, which may become Ground. The raise stopped every plan and split on a Model with such a component |

## Changes made while building GS-03 (2026-12-17)

Taken by the GS-03 stage under the same go, each open to Ed's veto.

| Id | Change | Why |
| --- | --- | --- |
| GS-D38 | When the joined wall's cut at the new grade traces the pieces as they are (by corners within 0.0254 mm), each with its side's boundary, the pieces are reported as they stand, `changes` false, and not joined | Without it a run at the same grade would erase and redraw every line it drew, and "the same grade again changes nothing" (host-checked for GS-02) would regress. Judging each piece alone, as first built, kept a grade moved by under 10 mm at the old line (review of PR #850) |
| GS-D39 | A joined wall is one row and one count. The row's `reference` is its first piece, and a new row field, `joins`, lists every piece (null for a wall that is one Face). `exempt` and `include` accept any piece | The plan's row shape had no place for a wall made of several Faces, and the dialog needs every piece to draw and locate it |
| GS-D40 | An old Face id that joining would remove, and that a record names or may name, leaves the joined wall in its pieces with that check's code as its reason (`reference.in_use`, or `copy.rule_missing` for data whose references cannot be read). The step checks again and rolls back | This is the reading of "a Face id another record names is not removed". Refusing the run would let one wall stop a hundred (GS-D3) |
| GS-D41 | Pieces are joined only when each Edge of the old line between them bounds exactly those two Faces, and the step refuses (`geometry.split_failed`) when that is no longer so | Erasing an Edge that also bounds a third Face would take that Face with it |
| GS-D42 | A piece with no other piece to join keeps its `cut_id` and is cut as it stands (GS-D33 stays for it). A joined wall left whole has no `grade`, or `{ "exempt": true }` when left out | The `cut_id` lets a piece set to Adiabatic and back join again later; a whole wall has nothing left to join |
| GS-D43 | `grade.line_assigned` reads any dictionary whose name starts `ph_composer.` on an Edge of the old line, and only for a joined wall that would change | Zones names no other feature (the plan's wording); a wall left as it stands erases nothing |
| GS-D44 | A new piece takes the old piece on its side it overlaps most; one overlapping none on its side takes the one it overlaps most on the other, then the largest on its side | The plan names only the first rule; a stepped surface can leave a new piece with no old piece on its side |
| GS-D45 | GS-03 merges on offline checks with host row GS05 owed, as GS-D34 did for GS-02. Erasing the line merging two Faces is not measured in PH-Composer: the stub models it, keeping the first Face by default, and a test runs the split with the first, the last and a new Face kept. The walkthrough's `manifold` now counts Edges, each bounding exactly two Faces | The conductor's brief for this stage. `Group#manifold?` read false on the host for the box, which holds opening components, with no open Edge (host result for GS01) |

## Changes made while building GS-04 (2026-12-17)

Taken by the GS-04 stage under the same go, each open to Ed's veto.

| Id | Change | Why |
| --- | --- | --- |
| GS-D46 | The dialog is one `GradeSplit` per Model session, owned by the Zones screen (`overview.js`), whose header button opens it on the Zones checked in the shown view, read through the view's `checkedZones` hook, or on every Zone | The checked set belongs to the shown view; the Zones screen is the one part that can read it and hand it over |
| GS-D47 | The grade line has its own `LocateHighlight`, under its own overlay id, which now draws solid and dashed lines. It stays through a selection change, a Locate and a panel click, and goes with `grade.hide`, a committed change, an Undo, a Redo or another Model shown; the dialog then draws it again for the new revision | The Locate outline clears on each of the first three, and the user selects walls to leave out while the dialog is open |
| GS-D48 | The line is drawn along the edges the pieces below and above share, not along the grade line | The raw line runs past the outline and across holes, and through small pieces that changed side |
| GS-D49 | A new query, `grade.selection`, answers SketchUp's selection as surface paths with a label, and `grade.get` names the saved surface in `surface_label` | Use selection had no operation, and Zones may not call Shading's selection read |
| GS-D50 | The plan's `summary` counts `changes`, and an optional `results` pages only the walls with those results | The dialog's lists need the walls left whole and left out from a paged plan, and Split walls needs to know whether anything changes |
| GS-D51 | **Select Ground walls** is a view command, `grade.select_ground`, that selects every Ground wall the plan reads through `faces.select`. Whether SketchUp shows a selection across Zones is not measured; host row GS06 reads it | One step to the Assembly for below grade, whatever the panel's checked set holds |
| GS-D52 | `floors_below` also reads the middle of each triangle of a Floor's mesh and the middle of its corners where that lies on it | GS-01's review: a pit or gap under the middle of a Floor was not seen |
| GS-D53 | GS-04 merges on its offline and browser checks with host rows GS06 and GS07 owed, as GS-D34 and GS-D45 did. No mockup was made: the PRD fixes the screen | The conductor's brief for this stage |

# Foundation interface: what it does

DATE: 2026-12-19
STATUS: Complete and archived ([evidence](../../native-acceptance/evidence/foundation-interface-2026-12-19.md))
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#782](https://github.com/ph-composer/ph-composer-skp/issues/782)

Phius section numbers are the 2024 Certification Guidebook v25.1.0: 1.4.4.4 (pp. 61-66), 1.4.4.6
(pp. 66-74), 1.4.4.7 (pp. 74-75) and I-3.6 (pp. 193-195).

## The job

A Phius consultant has a Model with Faces whose boundary condition is Ground. METr reduces the heat loss
through those Faces with factors it works out from the foundation interface (1.4.4.4). Today the list
arrives empty and the consultant fills it in METr after every import. They want to choose the foundation
type once, see the numbers PH-Composer found, correct any of them, and export.

## Types

| Type in the panel | Use | honeybee-ph class | PHX and METr type |
| --- | --- | --- | --- |
| Heated basement | Conditioned basement, walk-out basement, underground slab | `PhHeatedBasement` | 1 |
| Slab on grade | Slab with no basement or crawlspace | `PhSlabOnGrade` | 3 |
| Suspended floor | Floor over an unconditioned crawlspace outside the envelope | `PhVentedCrawlspace` | 4 |

Phius does not allow the unheated basement type (1.4.4.4), so it is not offered. Open piers get no interface:
their floor is Outdoors (I-3.6, option 2).

## Screen: Building Segment settings, Foundation section

Opened as today, from **Settings** on a Segment's heading row in the Zones tab. The new section sits after
Heat pump (`order: 70`) and uses the dialog's existing parts: `phc-segment-settings-row`, the number field
with its unit from `segment_settings.js`, `ui.button`, `ui.iconButton` and `phc-zone-option-help`.

1. **No interface.** One line and a button.
   - With Ground Faces: "This Segment has 184.2 m² of Ground floor and no foundation interface."
   - With none: "No Face in this Segment is Ground."
   - **Add foundation interface**. The first one starts as Heated basement when a Wall is Ground, otherwise
     Slab on grade.
2. **One block per interface**, headed by its type name, with a remove icon button. First row: **Type**, a
   select with the three types. Then one row per value in the table below.
3. **Each value** is a number field in the user's units. Blank follows the Model, and the placeholder shows
   the number found. Typing a number enters it. Clearing the field goes back to the Model. Under the rows,
   one help line says where the numbers come from, for example: "From 3 Ground floors in 2 Zones. Measured to
   the inside of the basement walls, 0.36 m thick."
4. **A value that cannot be found** has the placeholder "Enter" and the reason under it, for example: "No Wall
   in these Zones is Ground, so the depth is unknown."
5. **While the read runs** the placeholders read "Working out". Typed values stay editable. If the read is
   refused, the reason shows in place of the help line.
6. The add button is disabled at three, with the reason "METr takes up to three foundation interfaces."

Changing **Type** keeps values that mean the same thing in both types (area, floor U-value, perimeter) and
clears the rest. Save, Cancel and Undo are the dialog's own: one Undo step with the other sections.

## Values

| Value | Types | From the Model | If not found |
| --- | --- | --- | --- |
| Floor area | all | Sum of the Ground floor areas. Heated basement: reduced to the inside of the walls | Enter |
| Floor U-value | all | Area-weighted U-value of those floors' Assemblies, with ground films | Enter |
| Exposed perimeter | all | Edges of those floors that face outdoors, ground or an Attached zone. Heated basement: inside the walls | Enter |
| Mean depth below grade | Heated basement | Ground Wall area divided by the exposed perimeter, both at the outside | Enter |
| Basement wall U-value | Heated basement | Area-weighted U-value of the Ground Walls' Assemblies | Enter |
| Crawlspace wall height above grade | Suspended floor | None | Enter |
| Crawlspace wall U-value | Suspended floor | None | Enter |
| Crawlspace floor U-value | Suspended floor | None; blank is 5.678 W/m²K (1 Btu/hr·ft²·°F), an uninsulated floor (1.4.4.4) | Default |
| Crawlspace vent openings | Suspended floor | None; blank is 0 (1.4.4.4) | Default |

### Which floors an interface covers

- One interface covers every Ground floor in the Segment.
- A Heated basement with one other interface: Ground floors that join at one level are taken together. The
  basement covers each such group in which any Zone has a Ground Wall, so an inner Zone with no outside wall
  goes with the basement around it. The other interface covers the rest.
- Any other combination: PH-Composer cannot tell them apart. It finds nothing and says "Enter the values: two
  interfaces could cover these floors."

Depth and wall U-value count every Ground Wall in the Segment, so a two-level basement reads its full depth.

### Inside or outside

Phius measures a heated basement's area and perimeter from the inside of the walls, and the other two types
from the outside of the thermal envelope, where the number matches the area the energy model itself reports
(1.4.4.4). So PH-Composer takes the Model as drawn to the outside. It moves each exposed edge in by its wall's
Assembly thickness for a heated basement. A user who drew to the inside types the two numbers.

### Perimeter against conditioned space

Left out, as 1.4.4.4 asks:

- an edge shared in plan with another Ground floor, in any exported Segment;
- an edge whose Wall is Surface or To neighbour (`Adiabatic`), or is an air boundary.

An edge under a Wall to an Attached zone counts, because that space is not conditioned.

## Checks

All are warnings on the Export tab, from `ph_composer.foundation_interface.export_preflight`. None blocks export.

| Code | When | Message says |
| --- | --- | --- |
| `foundation_interface.missing` | A Segment has Ground Faces and no interface | Add one in the Segment's settings |
| `foundation_interface.value_missing` | A blank value cannot be found | Which values and why; that interface is left out of the export |
| `foundation_interface.no_ground` | A Segment has an interface and no Ground Face | Remove it, or classify the Faces |

An interface with a missing value is left out whole. honeybee-ph's own defaults (U 1.0, depth 2.5 m) never
reach a file.

The export report gets a **Foundation** table: Segment, type, each value, and whether it was entered or came
from the Model.

## Agent access

- `ph_composer.foundation_interface.segment.get`: the stored settings, with defaults.
- `ph_composer.foundation_interface.segment.suggest`: for a Segment and a list of types, each value found, its reason
  when not found, and the Zones it read.
- Writing uses the existing `ph_composer.zones.save_segment_settings` with the namespace
  `ph_composer.foundation_interface.segment`. No new write action.

## Out of scope

- Slab-edge insulation. The position exports as undefined (FI-D9).
- The unheated basement type.
- Cutting walls at grade (#792).
- The crawlspace's dehumidifier energy and Indoor airPLUS rules (1.4.4.4, I-3.6).
- A PH-Composer WUFI-Passive exporter (#764).
- PHPP's extra ground inputs (inner wall to the heated part, wind values).

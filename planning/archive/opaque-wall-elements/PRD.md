# Opaque wall elements: what they do

DATE: 2026-12-16
STATUS: Approved design (Ed, 2026-12-22), from the reviewed [mockup](mockups/README.md)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#786](https://github.com/ph-composer/ph-composer-skp/issues/786)

Phius section numbers are the 2024 Certification Guidebook v25.1.0: 1.4.4.6 (pp. 66-74) and 1.4.4.7
(pp. 74-75).

## The job

- **A door.** Phius models a panel door with no more than 33% glazing as an opaque assembly with the door's
  rated U-value, marked as an exterior door (1.4.4.6). The consultant has the rated value from a datasheet and
  a size from the door schedule.
- **Through-wall equipment.** A packaged unit's louver through an opaque wall counts as an opaque surface of at
  most R-2, with installation thermal bridges in section and in plan (1.4.4.6). A building may have one per
  room.

Today a door is entered as a frame and a g 0 panel, which stays fully supported, and equipment is cut into the
Wall by hand.

## The element

An element of a Window Type is Glazed or Empty, as today. One that is not Empty has **Export as**:

| Export as | Goes out as | Exterior door | U-value |
| --- | --- | --- | --- |
| Window (default) | An Aperture, as today | no | Frame and glazing |
| Opaque door | An opaque Door | yes | From frame and panel, or rated |
| Through-wall equipment | An opaque Door | no | Rated; starts at 2.839 W/m²K (R-2) |
| Opaque panel | An opaque Door | no | From frame and panel, or rated |

- **From frame and panel** is the element's Uw from the same products and size. It needs a panel with g 0.
- **Rated** is one number for the whole element with air films, above 0 and up to 5.5 W/m²K.
- Changing Export as keeps the products, the operation and both values, so changing back loses nothing.
- Psi-Install Types work per side as on a window. A blank side takes the Model default.

One Type can mix choices, so a door with a sidelight is one Type. The edge they share has no installation loss, as
between two glazed elements today.

## What comes from the Model

The U-value from frame and panel is worked out. Three values start filled: Window for Export as, R-2 for Through-wall
equipment and the Model's default Psi-Install Type on each side. The Model holds no rated U-value to read. Area,
side lengths and host come from the placed Unit.

## Screens

Everything is in the Window Types tab, in the parts that exist. The [mockup](mockups/README.md) shows each state.

1. **Builder card.** **Export as** is the first row. An opaque element adds **U-value**: a choice of From frame and
   panel or Rated, then the value. Equipment offers Rated only. While Rated, the Glazing, Frame and Operation rows
   give way to four edge rows that name the Psi-Install Type. The Glazing row reads **Panel** when its g-value is 0.
2. **Builder canvas.** An element with a g 0 panel, or an opaque one, is drawn solid. An opaque one also says so.
3. **Builder totals.** Uw and Uw,installed cover elements that export as windows. Opaque elements add
   U<sub>opaque</sub>. A Type with no windows shows U<sub>opaque</sub> and U<sub>opaque,installed</sub> only.
4. **Installs editor, Place, Convert, Reset, copy, flip and the Library** work as today.
5. **Schedule.** The area columns gain **Opaque elements**. Net Wall area leaves them out.

## Many equal sleeves

Make one Type with one Opaque element set to Through-wall equipment. Place it, then copy the Unit with SketchUp's
own Move and Copy; each copy gets its own identity, as Windows do today. #793 adds placing many in one step. A
change to the Type's size, U-value or installs reaches every Unit.

## Installation

Each perimeter side's psi-value times its length exports as a thermal bridge on the Building Segment, group
Ambient. Top and bottom are the section detail; left and right are the plan detail. A psi of 0 exports nothing.
Glazed elements keep theirs on the window, as today. The Thermal Bridges tab does not list these; the export
report does, under **Opaque elements**.

## Checks

| Code | Blocks | When |
| --- | --- | --- |
| `window_type.opaque_u_missing` | yes | A placed opaque element is Rated and has no value |
| `window_type.opaque_panel_transmits` | yes | From frame and panel, and the panel's g-value is above 0 |
| `window_type.equipment_u_low` | no | Through-wall equipment is better than R-2 |

An opaque element From frame and panel also needs the products a window needs. A g-value of 0 has no finding of its own.
The existing host, overlap, identity and geometry checks apply unchanged.

## Agent access

- `ph_composer.windows.types.grid.set_element_export` is new: one element's `export_as`, `u_source` and the rated
  value of that choice.
- `types.create`, `types.update`, `installs.save`, `grid.paste` and every Unit action take these elements.
- Type reads carry the choice, the resulting U-value, area and heat loss. Area reads gain `opaque_element_area_m2`.

## Out of scope

- A door to an Attached zone or another Zone. Windows have the same limit. It is PH-Composer's own: honeybee also
  takes a sub-face on a Surface Face.
- Assigning an Assembly to an Opaque element (OE-D4).
- Opaque Types shaped other than rectangles.
- Door condensation and comfort checks (#796).
- Glass Honeybee Doors from other tools, which PHX leaves out today.
- A PH-Composer WUFI-Passive exporter (#764), and a Grasshopper component for the door flag.

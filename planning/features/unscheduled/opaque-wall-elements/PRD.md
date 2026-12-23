# Opaque wall elements: what they do

DATE: 2026-12-16
STATUS: On hold. Predates the 2026-12-22 research: The element, Screens and Checks assume OE-D1, OE-D4, OE-D5 and OE-D11. Nothing below is authorized to build; see [RESEARCH.md](RESEARCH.md)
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

Today the first is faked with a g 0 glazing and the second is cut into the Wall by hand.

## The element

A Window Type is a grid of elements, each Glazed or Empty. **Opaque** is a third kind. An Opaque element has:

| Value | Choices | Starts as |
| --- | --- | --- |
| Use | Exterior door, Through-wall equipment, Panel | Exterior door |
| U-value | Whole element, with air films, as rated. Above 0, up to 5.5 W/m²K | Blank; 2.839 W/m²K (R-2) for Through-wall equipment |
| Psi-Install Type per side | As a glazed element's. A blank side takes the Model default | Blank |

It has no Glazing, Frame or operation. Only Exterior door exports as an exterior door.

One Type can mix kinds, so a door with a sidelight is one Type: an Opaque and a Glazed element side by side. The
edge they share has no installation loss, as between two glazed elements today.

## What comes from the Model

Nothing is suggested beyond three starting values: R-2 for Through-wall equipment, the Model's default
Psi-Install Type on each side, and, through Convert, the size of a rectangle the user drew. The Model holds no
rated U-value to read. Area, side lengths and host come from the placed Unit.

## Screens

Everything is in the Windows tab, in the parts that exist.

1. **Window Type Builder, selected elements.** The icon button that switches Glazed and Empty becomes one button
   that opens a `ui.ActionMenu` with **Glazed**, **Opaque** and **Empty**, the current one checked. A change that
   clears products asks first, as Empty does now.
2. **Builder canvas.** An Opaque element is drawn as a solid panel in the text tint, with its Use as a label when
   it fits. Its perimeter edges take psi-installs as glazing does.
3. **Builder card.** An Opaque element's card shows its name, **Use** (a select), **U-value** (a number field in
   the user's units) and the four installation rows. The Operation, Glazing and Frame rows are hidden. A help
   line follows Use:
   - Exterior door: "For a door with up to 33% glass. Enter the door's rated U-value. Model a door with more
     glass as Glazed."
   - Through-wall equipment: "The louver's face in an opaque wall, R-2 at most. Inside a window or curtain
     wall, keep it Glazed."
   - Panel: "Any other opaque piece, such as an access panel."
4. **Builder totals.** Uw and installed Uw cover glazed elements only. A Type with Opaque elements also shows
   **Opaque area** and **Opaque U-value**. A Type with no glazing shows only those two.
5. **Installs editor.** Opaque elements are drawn and painted like glazed ones.
6. **Type browser and Schedule.** A Type with Opaque elements says so in its size line, for example "0.91 × 2.13 m,
   exterior door". The Schedule's area columns gain **Opaque elements**; net Wall area leaves them out.
7. **Place, Convert, Reset, copy, flip and the Library** work unchanged.

In the viewport each Opaque element is one Face in the Unit, in a plain opaque material.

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
| `window_type.opaque_u_missing` | yes | A placed Opaque element has no U-value |
| `window_type.equipment_u_low` | no | Through-wall equipment is better than R-2 |
| `window_type.zero_g_glazing` | no | Every glazed element of a placed Type has a g-value of 0 |

`zero_g_glazing` says: "*Type* uses a glazing with a g-value of 0. For an opaque door, or equipment through an
opaque wall, make the element Opaque. Keep it for a spandrel panel, or a louver in a window or curtain wall." It
is advice only, because Phius itself asks for a solar gain of 0 in those two cases (1.4.4.6). A Type that also has
glazing with a g-value above 0 gets no warning. One finding per Type, not per Unit.

The existing host, overlap, identity and geometry checks apply to Units with Opaque elements unchanged.
`window_type.no_glazed_elements` becomes `window_type.no_elements`: every element is Empty.

## Agent access

- `ph_composer.windows.types.grid.kind` takes `opaque`.
- `ph_composer.windows.types.grid.set_element_opaque` is new: one element's `use` and `u_w_m2k`.
- `types.create`, `types.update`, `installs.save`, `grid.paste` and every Unit action take Opaque elements.
- Type reads carry each element's `kind`, `opaque` values, area and heat loss. Area reads gain
  `opaque_element_area_m2`.

## Out of scope

- A door to an Attached zone or another Zone. Windows have the same limit. It is PH-Composer's own: honeybee also
  takes a sub-face on a Surface Face.
- Assigning an Assembly to an Opaque element (OE-D4).
- Opaque Types shaped other than rectangles.
- Door condensation and comfort checks (#796).
- Glass Honeybee Doors from other tools, which PHX leaves out today.
- A PH-Composer WUFI-Passive exporter (#764), and a Grasshopper component for the door flag.

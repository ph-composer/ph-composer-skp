# Opaque doors and wall elements: research and prototype

DATE: 2026-12-22
STATUS: Research done and mockup ready for Ed's review. Nothing here is authorized to build
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#786](https://github.com/ph-composer/ph-composer-skp/issues/786)

Ed reviewed the plan on 2026-12-16 and sent it back to research. Where the plan and this file disagree, this file
wins. The [mockup](mockups/README.md) shows each choice below.

## What Ed said (2026-12-16)

- In practice a door has always been entered as an aperture: a frame, and a panel U-value with a g-value of 0.
  Certifiers usually ask about the frame and the infill panel, so that method answers them directly.
- PHPP, WUFI-Passive and METr also take an opaque door with one U-value, and some users want it. PH-Composer should
  support it. It is not urgent.
- The single U-value has to be worked out from the frame, the panel and the size first, with no worksheet to do
  it in. The window inputs already do that calculation.
- No separate Doors tab or workflow beside the apertures.

## Answer

Keep one element with the window inputs, and add **Export as** to it: Window (the default, as today), Opaque door,
Through-wall equipment or Opaque panel. An opaque element takes its U-value **from frame and panel** or as a
**rated** value. The door in the mockup loses 2.59 W/K with installation either way, because both routes use the same
frame, panel, size and psi-values.

The window route needs no work. The PHX run below carries it through, and `tests/python/test_window_sections.py`
covers a glazing with g 0. The opaque route needs PHX to read Doors first (OE-U2).

## Findings

### 1. honeybee and honeybee-energy

Read and run on honeybee-core 1.64.65 and honeybee-energy 1.123.23, the pinned versions.

- A `Door` is a planar sub-face of a Face, beside `Aperture`. `is_glass` is false by default. An opaque Door takes
  an `OpaqueConstruction`, a glass one a window construction.
- `Face.area` stays gross. `Face.punched_geometry` leaves out Apertures and Doors alike.
- A Door may sit in an Outdoors or a Surface Face. Ground and Adiabatic refuse any sub-face. So the PRD is wrong
  that honeybee stops a door to another Zone. That limit is PH-Composer's, the same one Windows have.
- A Door with no construction of its own takes the Room's, by default a generic insulated metal door. A missing
  construction is therefore silent, and PH-Composer must always write one.
- honeybee-energy adds its own air films. For a Door built for 1.208 W/m²K with 0.17 m²K/W of films,
  `construction.u_factor` reads 1.217 with standard films, and the Door's own `properties.energy.u_factor()` reads
  1.211, with films for its height. A test must compare the material's resistance, not either U-value.
- `Face.remove_doors()` has a defect: it clears the parent of the Face's Apertures, not of its Doors. A refused
  Door section must not call it on a Face that also holds Apertures.
- Grasshopper makes a Door with **HB Door**, opaque unless told otherwise, and attaches it with **HB Add Subface**.
  Neither the honeybee-grasshopper-ph nor the plus components mention Doors.

### 2. honeybee-ph

- Since 1.33.85 a Door has `properties.ph.is_exterior_door`, true by default. The pin here (1.33.92) and 2.0.3 both
  hold it, and it survives HBJSON.
- That is enough. A frame, a panel and psi-values stay on the window construction, and an opaque Door needs only a
  U-value and the flag. PH-Composer should always write the flag, since its default would mark a louver as a door.

### 3. PHX and its targets

One 10 × 8 × 3 m Room with a 0.914 × 2.134 m door, through HBJSON to METr. Results were the same on PHX 1.61.31,
the pin, and on 2.0.10.

| Case | METr Wall area | The door in METr |
| --- | --- | --- |
| No door | 108.0 m² | none |
| Aperture: frame, panel, g 0 | 106.05 m² | Its own transparent component, 1.95 m² |
| Opaque honeybee Door | 108.0 m² | **Missing.** Its area is counted as Wall |

The aperture row's `Uph` reads 1.302 where this door's Uw is 1.208. That is not an error: PHX writes the U-value of a
1.23 × 1.48 m reference window with installation included. It is no use for comparing the two routes.

| Target | Opaque door with one U-value | Installation |
| --- | --- | --- |
| METr | An opaque component with `eDoorC`. PHX always writes false | A thermal bridge. PHX leaves an opaque component's psi fields empty |
| WUFI-Passive | An opaque component with `ExteriorDoor`. PHX does not write it | A thermal bridge |
| PHPP 10 | A door cell in `Areas`, group 7. The user takes the area out of the wall by hand. PHX maps the cell and never writes it | The manual's symbol for this U-value includes installation |

WUFI-Passive does hold such doors. A reference file in PHX's own tests, saved by WUFI-Passive 3.3, has opaque
components marked as exterior doors. One of the five is listed inside an opaque wall's polygon, as a window would be.
The others have no host. So the format allows an opaque polygon inside another, which the plan left open. It does
not show that WUFI-Passive or METr takes the door's area out of the wall.

### 4. Phius and PHI

| Case | Phius 2024 Guidebook v25.1.0 | PHI, PHPP 10 manual |
| --- | --- | --- |
| Frame and panel known | Described for spandrel panels, which are windows with no solar gain. Not described for doors (1.4.4.6, pp. 66-74) | The normal route: a door is a window whose panel has g 0 (18.2 and 18.3.4, pp. 186-205) |
| Only a whole-door U-value | The written route for a door with up to 33% glass: opaque, at the rated value, marked as an exterior door (1.4.4.6) | The door cell in `Areas` (16.7, pp. 144-169) |
| Louver through an opaque wall | Opaque, R-2 at most, with installation bridges in section and plan (1.4.4.6) | Not covered in the sections read |
| Louver in a glazing system | Glazed: U 0.5 Btu/h·ft²·°F (2.84 W/m²K), no solar gain, glazing-edge psi 0, installation on the frame (1.4.4.6, p. 69) | Not covered in the sections read |

- **The two programs lead with opposite routes**, so neither can be the only one.
- Phius's written route and Ed's experience differ. The Guidebook neither offers nor forbids frame and panel for a
  door. Ed reports that certifiers ask for both. No written certifier answer was found.
- Phius asks for performance data on opaque doors as on windows (1.4.2.5, pp. 47-49), so a rated value needs a
  source.

## What the two routes change in a result

The inputs give the same transmission loss. These can still differ:

- Sun on the outside surface. An opaque construction made of honeybee's no-mass material has a solar absorptance
  of 0.7 unless told otherwise, and PHX writes it to METr as `absEC`. The same field on a window is always 0.4. The
  export must set the opaque value on purpose. A comparison in METr must use one value for both routes, or it
  measures the default and not the program. No comparison was run.
- The report files the door under doors or under windows, which moves the average window U-value.
- Window comfort checks (#796) read a window and skip an opaque door.

## For Ed to decide

Each has a recommendation, shown first in the mockup. Ask them one at a time.

| Id | Question | Recommendation | Journey |
| --- | --- | --- | --- |
| OE-Q1 | Is **Export as** on each element, with Window as the default? | Yes. It changes nothing for today's doors, and a door with a sidelight can mix routes. It replaces the third element kind of OE-D1 | 1, 3 |
| OE-Q2 | Can an opaque element take its U-value from frame and panel, or as a rated value? | Both. From frame and panel needs a g 0 panel, since an opaque door cannot carry sun. A door with a small lite uses its rated value. This reopens OE-D4 | 1, 2, 3 |
| OE-Q3 | Do sleeves use the same element or their own list? | The same element. Placement, copies, repair, the Library and the Schedule already work there | 4, 5 |
| OE-Q4 | Where does an opaque element's installation loss go? | Thermal bridges, as OE-D7 says. Phius asks for it for louvers, and PHX has nowhere else to put it in METr. A PHPP export would fold it into the U-value itself, at the export | 1, 4 |
| OE-Q5 | Does PHX start reading opaque Doors (OE-U2)? | Yes, once OE-Q1 to OE-Q4 are settled. No opaque route works without it. It changes results for any HBJSON that already holds opaque Doors | none |

## Not proven

- That METr takes an opaque child polygon's area out of its host, and shows `eDoorC` as its Exterior door box. Ed's
  condition of 2026-12-16 covers both: one synthetic file is checked in METr before the PHX release.
- That WUFI-Passive reads the same from PHX's XML. This needs a Windows machine.
- Whether METr's demand is the same for both routes, sun and sky included.
- That a Phius certifier accepts frame and panel for a door in writing.

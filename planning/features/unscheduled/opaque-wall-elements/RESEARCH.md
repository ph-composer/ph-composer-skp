# Opaque doors and wall elements: research and prototype

DATE: 2026-12-16
STATUS: Requested. Research not started
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#786](https://github.com/ph-composer/ph-composer-skp/issues/786)

Ed reviewed the plan on 2026-12-16 and sent it back to research. The plan was written before this and parts of it
disagree with what follows; where they do, this file wins.

## What Ed said

- In practice a door has always been entered as an aperture: a frame, and a panel U-value with a g-value of 0.
  Certifiers usually ask about the frame and the infill panel, so that method answers them directly.
- PHPP, WUFI-Passive and METr also take an opaque door with one U-value, and some users want it. PH-Composer should
  support it. It is not urgent.
- The single U-value has to be worked out from the frame, the panel and the size first, with no worksheet to do
  it in. The window inputs already do that calculation.
- No separate Doors tab or workflow beside the apertures.

## To find out

1. How honeybee core and honeybee-energy represent and use a Door: opaque and glass, constructions, boundary
   conditions, area taken from the parent Face, Doors inside an Aperture or Face, and what the Ladybug and
   Grasshopper components make.
2. What honeybee-ph carries for a Door today, and what it would need. It gained an exterior door flag in 1.33.85,
   published the same day before this review; nothing uses it yet, so it can change.
3. What PHX does with a Door for each target (it drops an opaque one today and counts its area as wall), and how
   PHPP, WUFI-Passive and METr each take an opaque door: the inputs, how the area leaves the wall, and whether
   installation psi-values apply.
4. What Phius and PHI ask for. Phius 2024 1.4.4.6 models a door with up to 33% glazing as opaque with its rated
   value; check that against what certifiers accept for a frame and panel.

## To prototype

- One element with the window inputs, frame and panel, that can export either way: as an aperture with g 0, or as
  an opaque door whose U-value PH-Composer works out from the same frame, panel and size. The user enters a door
  once, and the single U-value stops being extra work.
- A typed, rated whole-door U-value for a user who has only that.
- Through-wall sleeves and louvers in the same element, or apart from it.
- A clickable mockup in the Windows tab before any code.

## Changes the plan needs

- OE-D11, the advice against a g-value of 0, goes. A frame and panel with g 0 is a supported way to enter a door, not
  a workaround, and gets no finding.
- OE-D4, one U-value and no build-up, is open again.
- OE-U2, PHX reading opaque Doors, waits for this research. When it ships, one synthetic file is checked in METr
  before the release (Ed, 2026-12-16), because it changes results for existing HBJSON with opaque Doors.

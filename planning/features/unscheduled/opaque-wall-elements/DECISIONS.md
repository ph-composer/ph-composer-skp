# Opaque wall elements: decisions

DATE: 2026-12-16
STATUS: Decided. Ed approved OE-Q1 to OE-Q5 as recommended on 2026-12-22. The PHX release waits for the METr check (Ed, 2026-12-16)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#786](https://github.com/ph-composer/ph-composer-skp/issues/786)

| Id | Decision | Rejected | Why |
| --- | --- | --- | --- |
| OE-D1 | Every element that is not Empty has **Export as**: Window (the default), Opaque door, Through-wall equipment or Opaque panel (OE-Q1, OE-Q3) | A third element kind; a separate hosted object or a Sleeves list with its own Type, tool and schedule | Today's doors do not change, and a door with a sidelight mixes both in one Type. Placement, copies, repair, the Library and the Schedule already work for a Window Unit |
| OE-D2 | It exports as a Honeybee Door in the host Face | A hole in the Wall with a small Wall Face in it, which PHX already reads | A Door is honeybee's own opaque sub-face, so the Wall stays one Face with its own id in the HBJSON. The hole would need a way for Windows to change a Zones Face. The exterior door flag needs PHX work in either case |
| OE-D3 | PHX reads opaque Doors (OE-Q5), and honeybee-ph carries the flag (released in 1.33.85) | Writing the flag into `user_data` for PHX to find | Today PHX leaves a Door out and gives its area to the Wall, for any model from any tool. The flag is a real property and belongs in the data model |
| OE-D4 | An opaque element's U-value comes **from frame and panel** or is **rated**, films included (OE-Q2). Equipment is always rated. No Assembly | One typed value only; a choice of Assembly | The window inputs already give the whole-door value, so a door is entered once. A user with only a rating can type it. A large panel with its own build-up can be a Face with an Assembly, as today |
| OE-D5 | **Export as** decides the exterior door flag, and the export always writes it | A separate checkbox | A louver marked as a door cannot happen. honeybee-ph's own default is true |
| OE-D6 | Export as and the U-value are stored on the element | A door product in the Library, beside Glazings and Frames | The Type is already the repeatable thing and already copies to the Library |
| OE-D7 | An opaque element's installation psi-values use Psi-Install Types and export as thermal bridges (OE-Q4) | Edge assignments in the Thermal Bridges tab; folding them into the U-value | Phius wants louver installation as bridges in section and plan (1.4.4.6). A Window Unit's edges are not Zone edges, so they cannot be assigned. Folding them in would hide them from a reviewer |
| OE-D8 | Equal sides are one thermal bridge with a quantity, per Zone, Type, Psi-Install Type and length | One per side per Unit | 60 sleeves would add 240 rows |
| OE-D9 | Uw covers elements that export as windows. Opaque U-value is shown beside it | One blended U-value | Window performance checks read Uw. A door would distort them |
| OE-D10 | The R-2 limit is a warning, on the whole U-value with films | Refusing a better value; R-2 for the louver without films | A project may have a tested value that Phius accepts. Counting films inside R-2 gives the higher heat loss |
| OE-D11 | No finding for a g-value of 0 (Ed, 2026-12-16) | Advice to make the element opaque | Frame and panel with g 0 is a supported way to enter a door |
| OE-D12 | The U-value limit is 5.5 W/m²K | 12, as for glazing | The export takes 0.17 m²K/W of films out of it, so a value of 5.88 or more leaves no material |
| OE-D13 | Window Type stays the name, and the tab stays Windows | Renaming to Openings | It would touch every screen, operation id and guide for no change in use |
| OE-D14 | From frame and panel needs a panel with g 0; otherwise Export is blocked | Dropping the sun silently | An opaque door cannot carry solar gain. A door with a small lite uses its rated value |
| OE-D15 | The door's rated value and the equipment's value are kept apart | One value for both | Trying Through-wall equipment on a door must not leave it at R-2 |
| OE-D16 | The export sets solar absorptance 0.4 on opaque elements. **Chosen by Claude, not asked** | honeybee's no-mass default of 0.7 | PHX writes 0.4 for windows, so the two routes start equal |

## Not settled

- Whether METr and WUFI-Passive take an opaque child polygon's area out of its host, as they do a window's. A file
  saved by WUFI-Passive holds one, so the format allows it ([RESEARCH.md](RESEARCH.md)). The trace proved only a Wall with a real hole. OE-U2 builds the child polygon. If row OE05 shows the Door missing
  or its area counted twice, PHX writes the host polygon with the hole cut in it instead. The HBJSON does not change.
- Whether METr shows `eDoorC` as its Exterior door box. The key is PHX's public one and every reference file holds
  false. OE-U2 writes it, and row OE05 checks the import.
- Whether WUFI-Passive reads PHX's `ExteriorDoor` node. Saved WUFI files in the PHX tests hold it with both values.
  Opening a file needs a Windows machine.

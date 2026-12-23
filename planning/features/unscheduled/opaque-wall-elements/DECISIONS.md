# Opaque wall elements: decisions

DATE: 2026-12-16
STATUS: On hold. OE-D1, OE-D4 to OE-D7, OE-D9 and the PHX half of OE-D3 are reopened by the 2026-12-22 research, and OE-D11 is withdrawn (Ed, 2026-12-16). Nothing below is authorized to build; see [RESEARCH.md](RESEARCH.md)
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#786](https://github.com/ph-composer/ph-composer-skp/issues/786)

| Id | Decision | Rejected | Why |
| --- | --- | --- | --- |
| OE-D1 | Opaque is a third kind of Window Type element | A separate hosted object with its own Type, tool and schedule | Placement, copies, identity repair, re-hosting, Zone copy, Convert and the Library already work for a Window Unit, in about 40 files. A door with a sidelight needs both kinds in one frame |
| OE-D2 | It exports as a Honeybee Door in the host Face | A hole in the Wall with a small Wall Face in it, which PHX already reads | A Door is honeybee's own opaque sub-face, so the Wall stays one Face with its own id in the HBJSON. The hole would need a way for Windows to change a Zones Face. The exterior door flag needs PHX work in either case |
| OE-D3 | PHX reads opaque Doors (held, OE-Q5), and honeybee-ph carries the flag (released) | Writing the flag into `user_data` for PHX to find | Today PHX leaves a Door out and gives its area to the Wall, for any model from any tool. The flag is a real property and belongs in the data model |
| OE-D4 | One U-value per element, films included. No Assembly | A choice of U-value or Assembly | Phius wants the rated total; layers need not match the real door (1.4.4.6), and the louver rule is one number. The issue allows either. Windows would also have to require Assemblies. A large panel with its own build-up can be a Face with an Assembly, as today |
| OE-D5 | **Use** decides the exterior door flag | A separate checkbox | A louver marked as a door, or the reverse, cannot happen. Use also sets the help text, the R-2 start and its check |
| OE-D6 | U-value and Use are stored on the element | A door product in the Library, beside Glazings and Frames | The Type is already the repeatable thing and already copies to the Library. A fourth product kind would hold one number |
| OE-D7 | Installation psi-values use Psi-Install Types and export as thermal bridges | Entering them as edge assignments in the Thermal Bridges tab; folding them into the U-value | Phius wants louver installation entered as thermal bridges in section and plan (1.4.4.6). A Window Unit's edges are not Zone edges, so they cannot be assigned, and dozens of sleeves would each need it. Folding them in would hide them from a reviewer |
| OE-D8 | Equal sides are one thermal bridge with a quantity, per Zone, Type, Psi-Install Type and length | One per side per Unit | 60 sleeves would add 240 rows |
| OE-D9 | Uw stays glazed only; opaque area and U-value are shown beside it | One blended U-value | Window performance checks read Uw. A door would distort them |
| OE-D10 | The R-2 limit is a warning, on the whole U-value with films | Refusing a better value; R-2 for the louver without films | A project may have a tested value that Phius accepts. Counting films inside R-2 gives the higher heat loss |
| OE-D11 (withdrawn) | A g-value of 0 is advice, and only when no element in the Type has a real g-value | Blocking; warning on every g 0 element | Phius asks for it in a louver within a glazing system and in spandrel panels |
| OE-D12 | The U-value limit is 5.5 W/m²K | 12, as for glazing | The export takes 0.17 m²K/W of films out of it, so a value of 5.88 or more leaves no material |
| OE-D13 | Window Type stays the name, and the tab stays Windows | Renaming to Openings | It would touch every screen, operation id and guide for no change in use |

## Not settled

- Whether METr and WUFI-Passive take an opaque child polygon's area out of its host, as they do a window's. A file
  saved by WUFI-Passive holds one, so the format allows it ([RESEARCH.md](RESEARCH.md)). The trace proved only a Wall with a real hole. OE-U2 builds the child polygon. If row OE05 shows the Door missing
  or its area counted twice, PHX writes the host polygon with the hole cut in it instead. The HBJSON does not change.
- Whether METr shows `eDoorC` as its Exterior door box. The key is PHX's public one and every reference file holds
  false. OE-U2 writes it, and row OE05 checks the import.
- Whether WUFI-Passive reads PHX's `ExteriorDoor` node. Saved WUFI files in the PHX tests hold it with both values.
  Opening a file needs a Windows machine.

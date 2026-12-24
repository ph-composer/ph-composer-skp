# Opaque wall elements: build plan

DATE: 2026-12-16
STATUS: Revised 2026-12-24. OE-01 merged as PR #973. OE-02 and OE-03 are built as written, but for the notes under each
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#786](https://github.com/ph-composer/ph-composer-skp/issues/786)

## What was checked

Run on 2026-12-16 on PHX 1.61.9 with honeybee-ph 1.33.77 (this repository's pins), and again on the current
sources of both. One 10 m by 8 m by 3 m Room with a 2 m² opaque piece of R 0.5 m²K/W in a Wall, written to HBJSON,
read back and sent through PHX.

| Case | METr Wall area | Opaque piece |
| --- | --- | --- |
| No piece | 108 m² | none |
| Honeybee Door | 108 m² | Missing from METr and WUFI. The Door survives the HBJSON |
| Wall with a hole and a small Wall in it | 106 m² | Its own 2 m² component, U 2.0 |

Read in the code:

- PHX reads `face.apertures` only (`from_HBJSON/create_building.py`, `_bare_project.py`). Its face merge puts
  back Apertures only, so a merge would drop Doors too (`cleanup_merge_faces.py`).
- The METr writer sets `eDoorC` to false for every component. The WUFI writer has no `ExteriorDoor` node.
- honeybee-ph has no `ph` properties on a Door.
- PHX's `u_value` leaves films out: R 0.5 came back as 2.0.
- `ThermalBridgeSection.conformance` refuses any thermal bridge in the Model that it did not report itself.

## Record

A Window Type element that is not Empty gains two keys. Its kind, products, operation and installs do not change:

```json
{ "export_as": "opaque_door",
  "opaque": { "u_source": "rated", "rated_u_w_m2k": 1.2, "equipment_u_w_m2k": null } }
```

`export_as` is `window`, `opaque_door`, `through_wall_equipment` or `opaque_panel`; absent reads `window`. `u_source`
is `frame_and_panel` or `rated`. Equipment reads `equipment_u_w_m2k` and ignores `u_source`; the others read
`rated_u_w_m2k` when rated. Both values are null, or above 0 and up to 5.5. An Empty element refuses both keys.
Windows owns all of it, through its existing record kind, operations and sections.

## Export path

| PH-Composer | HBJSON | PHX | METr | WUFI XML |
| --- | --- | --- | --- | --- |
| Element outline | `Door` in the host Face's `doors` | A `PhxComponentOpaque`; its polygon is a child of the host's | Its own `lComponent` row; id in the host polygon's `idPolyI` | Its own `Component`; `IdentNrPolygonsInside` |
| U-value, rated or worked out | `OpaqueConstruction` with one `EnergyMaterialNoMass`, R = 1/U − 0.17, named by a digest of U-value and host Face type so equal sleeves share one | `PhxConstructionOpaque` | `idAssC`, `Uph` | `IdentNrAssembly` |
| Export as is Opaque door | `properties.ph.is_exterior_door` (OE-U1) | `is_exterior_door` (OE-U2) | `eDoorC` | `ExteriorDoor` |
| Host Wall area | Face less its sub-faces | Net area less the Door | `areaC` | From the inside polygons |
| Psi per side | `PhThermalBridge` on the Zone's Room (on the `BldgSegment` before honeybee-ph 2) | `PhxComponentThermalBridge` | `lTbZ` | Thermal bridges |

The material's solar absorptance is set to 0.4 (OE-D16). 0.17 is the wall's films, 0.13 inside and 0.04 outside. A RoofCeiling host uses 0.14.

## Stages

### OE-U1: honeybee-ph

- New `honeybee_ph/properties/door.py`: `DoorPhProperties` with `is_exterior_door` (default true; absent reads
  true) and `id_num`. Register it in `_extend_honeybee_ph.py`, and apply it in `ModelPhProperties`, which handles
  Apertures only now. Follow `honeybee_phhvac/properties/door.py` and the `hbjson-serialization-contract` and
  `ironpython-27-compatibility` skills.
- Tests: round trip alone and through a Model with a Door and an Aperture in one Face; duplicate; an old file.
- Merging publishes a release.

### OE-U2: PHX

- `create_building.py` and `_bare_project.py`: one `PhxComponentOpaque` per opaque Door, with its host's zone,
  exposure and face type, added beside the host. Glass Doors stay out, with a logged warning.
- `model/geometry.py`: a polygon holds the area of its opaque children. The host's gross and net areas leave it out
  in `model/components.py`, `PHPP/phpp_model/areas_surface.py`, `to_PPP/ppp_schemas.py` and METr's assembly votes.
  The envelope's total area must not change when a Door is added.
- `model/components.py`: `is_exterior_door`, default false, in `unique_key` and `__eq__`, so a door never merges
  into a Wall with the same construction.
- `create_assemblies.py`: collect Door constructions. `cleanup_merge_faces.py`: put Doors back after a merge.
- Writers: `eDoorC`, and `ExteriorDoor` only when true, so other reference files stay the same.
- Work from PHX 2.x `main`. The check ran the same on 2.0.10 ([RESEARCH.md](RESEARCH.md)).
- Tests: the three cases above with a Door now at 106 m² and 2 m²; with and without component grouping and face
  merge; a Door and an Aperture in one Wall; two Doors, one flagged; envelope area unchanged; METr, WUFI, PPP and
  PHPP rows.
- honeybee-ph already holds the flag. Merging publishes a release, so **the pull request stays unmerged until one
  synthetic file passes OE05's area and exterior door checks in METr** (Ed, 2026-12-16). The release note says that HBJSON from any tool
  that already holds opaque Doors now exports them, so those models' results change.

### OE-01: pins and the Door section

- Move the PHX pin to the release that reads Doors: `pyproject.toml`, `uv.lock` and the runtime manifest. PHX is on
  2.x, so this follows [PR #942](https://github.com/ph-composer/ph-composer-skp/pull/942), which moves both pins there.
- New `python/ph_composer_translation/door_sections.py` and `contract/door_records.py`:
  - `DoorSection`, id `ph_composer.windows.export.doors`, attaches at `FACE` and needs the Faces section. It checks
    its host as `ApertureSection` does, uses #800's fit and inset, checks overlap with Apertures, and removes only
    its own Doors on a refusal. honeybee's `remove_doors` detaches the Face's Apertures, so it cannot be used.
  - `OpaqueInstallSection`, id `ph_composer.windows.export.opaque_installs`, attaches at `ROOM`. One
    `PhThermalBridge` per record: a `LineSegment3D` of the side's length, psi, group `15-Ambient`, quantity.
    It marks its bridges with the `user_data` key `psi_install_type_id`, which the Ruby contributor declares in
    `user_data_keys`.
- `thermal_bridge_sections.py`: conformance checks only bridges carrying its own `thermal_bridge_type_id` key. Each
  section then answers for its own.
- `window_sections.py`: the net area in `window_face_areas` leaves out Doors.
- `composition.py` lists both. The Windows feature registers both contributors with no rows yet.
- As built: the Face rules both sections share are in `sub_faces.py`, both sections are required for export, and
  `context/CONTRACTS.md` ("Translation sections and artifacts") holds the record shapes OE-02's rows must have.
- Tests: fixture records through to METr: areas, U-value, flag and bridges; a door on the floor line; a door that
  overlaps a window; a construction that cannot be built; both bridge sections on one Segment.

### OE-02: the element

- `types/schema.rb`: the two keys and their rules. `grid_operations.rb`: paste, merge, split and flip carry them, and
  Empty drops them. `declarations/{grid,records,shapes}.rb`: `set_element_export`. The element's kind, edges and
  installs need no change.
- `thermal.rb`: a rated element's heat loss is U × area plus its installs and needs no products. One from frame and
  panel uses today's calculation. Type totals for Uw cover windows only, with `opaque_area_m2` and `h_opaque_w_k`
  beside them.
- `units/definition_plan.rb`: each element's `export_as` joins the signature, so a change redraws. A rated element
  is one Face with no frame. `definition_writer.rb`: the opaque material. `units/areas.rb`: `opaque_element_area_m2`, taken out of net opaque area.
- `export_assessment.rb`: Door rows `wdr_<digest of Unit and element>`, with no construction rows; install rows
  grouped as OE-D8 says, through `export.rb`'s one cached assessment. `codes.rb`, `refuses.rb`, and the report's
  **Opaque elements** table.
- Library: a Type with opaque elements copies both ways. Update `docs/LIBRARY_FILE_FORMAT.md`.
- Tests: the record rules; each operation; a mixed Type's shared edge; totals; geometry and Reset; a placed Type
  changed from Window to Opaque door; door to equipment and back keeps both values; Zone copy; every code in the PRD;
  a g 0 window with no finding; 60 equal sleeves giving one bridge row per side length and Psi-Install Type; export to METr.
- Docs: `context/CONTRACTS.md`, `UBIQUITOUS_LANGUAGE.md` (Element, Export as, Opaque element), `AGENT_INTERFACE.md`,
  `docs/AGENT_GUIDE.md`, API version.
- As built: `types/element_export.rb` is the one reader of the two keys. A key that says only what its absence says is not
  stored, so a Type that never had an opaque element keeps its library fingerprint. A worked-out U-value above 5.5 blocks
  export as `window_type.construction_unavailable`, since the opaque material could not carry it. The Doors section also
  reports each host Face's areas, because the Apertures section lists only Faces with an Aperture. Restore and Convert's
  Copy from take opaque elements. A library import takes one Type whose Export as changes at a time, as for a resize.
  `docs/LIBRARY_FILE_FORMAT.md` is not changed yet: RI-06 (#791) was editing it. `context/CONTRACTS.md` has the row.

### OE-03: the panel

- `html/features/windows/`: `editor.js` (totals), `cards.js` (Export as, U-value, edge rows), `canvas.js`, `install_editor.js`, `form.js`,
  `type_list.js`, `schedule.js`, `audit.js`, `library.js`, `convert_review.js`, `windows.css`. Load the
  `ph-composer-ui-polish` skill first. A CSS change needs the Design System re-sync in `.agents/stage-brief.md`.
- Tests: each Export as choice in each view, rated and worked-out values, unit conversion, read-only state, paste onto
  an opaque element, totals with no windows. UI preview checks in light and dark.
- `docs/PRODUCT.md`: "Doors and through-wall equipment" under "Define and place windows".
- As built: `element_export.pure.js` is the panel's one reader and word list, which Import from library uses too, and
  `export_rows.view.js` holds the card's two rows. The panel has no dark theme, so the checks run in light only.
  `form.js` needed nothing. The Export tab's 5.5 W/m²K limit on a worked-out U-value has no finding in the Type read, so
  the panel says it on the U-value row and in the Types list. The U-Values tab gives opaque elements a line of their own,
  which the mockup did not draw. Opaque is marked on the drawing as Empty is. `tests/ruby/window_opaque_panel_test.rb`
  writes the Types that the JavaScript tests and the preview draw.

## SketchUp rows

Proposed ids; the stage adds them to `planning/native-acceptance/cases.json`. All need SketchUp.

| Id | Stage | Check | Needs |
| --- | --- | --- | --- |
| OE01 | OE-02 | Bridge: place a door Type; one Face per element, the Wall is cut, area reads are right | SketchUp, bridge only |
| OE02 | OE-03 | Make a door Type, place it on the floor line, one Undo, Redo | SketchUp, panel |
| OE03 | OE-03 | Place a sleeve, Move and Copy it into an array; each copy gets its own id; change the Type's U-value | SketchUp, native gesture |
| OE04 | OE-03 | Switch a placed Type from Window to Opaque door; every Unit redraws; Undo | SketchUp, panel |
| OE05 | OE-03 | Import the METr file: door ticked as Exterior door, sleeve not, Wall area reduced, bridges listed; it calculates | SketchUp, METr |

## Done when

#786's four wants hold, OE01 to OE05 pass or are listed as owed, and `context/CONTRACTS.md` holds the contract.

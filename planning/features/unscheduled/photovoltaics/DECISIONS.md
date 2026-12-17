# Photovoltaic systems: decisions

DATE: 2026-12-16
STATUS: Taken for Ed under his go of 2026-12-16. Each row is open to his veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#776](https://github.com/ph-composer/ph-composer-skp/issues/776)

| Id | Decision | Rejected | Why |
| --- | --- | --- | --- |
| PV-D1 | An array belongs to one Building Segment. The export puts it on that Segment's first Zone's Room | A Zone, through Serves, as other equipment | PV serves the case, and PHX makes one case per Segment. On a Zone the choice would look as if it meant something |
| PV-D2 | The array is an equipment record; which Segment has it is stored on the Segment, in an extension Mechanical owns | A Segment id on the array | Equipment families may not name Zones' records (a test holds it). Deleting or copying a Segment already handles its extensions |
| PV-D3 | Only `photovoltaics.assign` and create write that list, and they move an array, never add it to a second Segment | Letting two Segments share one | It would count twice. Other equipment may span Segments because each case needs the whole item |
| PV-D4 | A new array goes to the Model's default Segment | No Segment until chosen | Make Zone does the same, and most Models have one Segment |
| PV-D5 | Capacity in kW exports as honeybee-ph's `array_size`, and also in the name | A new kW field; the name alone | METr and WUFI-Passive both read that field in kW. Phius wants it in the name too (1.4.4.14) |
| PV-D6 | One size, the capacity. No array area | Both, as the issue lists | Neither METr nor WUFI-Passive has a place for an area. honeybee-ph calls the field m², which is wrong for what it feeds |
| PV-D7 | The factor starts blank, and a blank leaves the array out with a warning | Starting at 100%, honeybee-ph's default | 100% would overstate the credit on every CORE project without a word |
| PV-D8 | Production is the full yearly total, and the factor is separate | One number, already reduced | It is what METr multiplies, and what 1.4.4.14 asks for. A reviewer can check both |
| PV-D9 | With the calculator chosen, METr works out the factor | Phius's curve in PH-Composer | The curve's numbers are only in the workbook and the two energy programs |
| PV-D10 | Build on today's pins first; location and method follow the upstream releases | Waiting for both releases | On-site arrays with a typed factor work today (proved). That is what on-site ZERO and CORE non-residential need. For CORE residential Phius wants the calculator option chosen (1.4.4.14), so until PV-03 the user types the factor from Phius's calculator and changes the option in METr |
| PV-D11 | The three new honeybee-ph values may be unset, and an unset one exports exactly as today | Correcting every file at once | PHX writes METr's two utilization fields into each other's place. Correcting old HBJSON would switch it from a typed factor to METr's calculator and change its results. One path does change: a WUFI XML that PHX wrote states method 2, so converting it to METr will choose the calculator. WUFI-Passive already reads that file so |
| PV-D12 | PH-Composer sends 100% for an off-site array and leaves the off-site factor to METr | Sending N-4.2's multipliers as well | METr's own option list holds them, so sending them would apply them twice. Expected, not yet seen: row PV05 decides |
| PV-D13 | PV-03 makes Mechanical require Certification | Leaving out the program checks | An off-site array on CORE earns nothing, and nobody would see why. Programs already requires it |
| PV-D14 | Change to PV-D4, in PV-01: a new array goes to the Model's default Segment, and to none while the Model has no Zone and so no default Segment yet | Creating a Segment for it | Only Zones makes a Segment, and Mechanical reads the default through `ph_composer.zones.options.all`, which answers none before the first Zone. The array then warns `mechanical.pv_unassigned` until assigned |
| PV-D15 | In PV-01, the export record is flat (`capacity_kw`, `annual_production_kwh`, `utilization_factor` beside the ids), with `building_segment_id`, not the plan's nested `values` | A nested `values` object | Every other mechanical export record is flat, and the Python contract reads them the same way |
| PV-D16 | In PV-01, `pv_across_segments` and `pv_unassigned` count only Segments with an exported Zone | Counting every Segment | The export sees only those Segments' lists, and the preflight and the reads must give the same findings as the export. An array in a Segment with no exported Zone produces nothing, so it is unassigned |
| PV-D17 | Change to PV-02's tests: the browser check captures the table with the page asking for a light and then a dark scheme, and asserts the colours are the same | UI preview checks in light and dark themes | The panel has one theme: `base.css` has no `prefers-color-scheme` rule and the Design System says the panel has no dark theme. Checking both schemes shows a dark system setting leaves the table as it is |
| PV-D18 | Change to the PRD's table, in PV-02: no Source column. Manufacturer, Model and Notes close the table, as on every other equipment table | A Source column | "As other equipment" asks for the shared equipment table, which shows no Source; the record keeps its source as every equipment record does |
| PV-D19 | In PV-02, Capacity is a new `electric_capacity` quantity, kW in SI and IP, and Annual production the existing `annual_energy`, kWh/yr in both | The heat pumps' `capacity` quantity | That one shows kBtu/h under IP. An array's nameplate rating, METr and WUFI-Passive all use kW |

## Not settled

- **Whether METr's calculator runs for the 2021 and 2024 programs.** Its help text speaks only of PHIUS+ 2015 and 2018.
  Row PV05 checks it. If it does not, PV-03 drops that choice and the factor is always typed.
- **Whether METr applies the off-site factors.** Its option list holds one for each kind, but no file has been loaded to
  see the result. If it does not apply them, 100% would give ZERO projects too much credit. Row PV05 must pass before
  PV-03 merges; if it fails, PH-Composer sends N-4.2's factor instead.
- **Whether Ed wants PV-U2's one changed path** (PV-D11). It is the same kind of change as OE-U2 in the opaque elements
  plan, though much narrower.
- **WUFI-Passive's option numbers.** A WUFI-made METr file shows that the on-site method has the same numbers in both.
  Location and off-site kind are assumed to. Opening a file needs a Windows machine.

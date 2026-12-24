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
| PV-D20 | In PV-03, no pin moves: the pins PV-02 left, PHX 1.61.26 and honeybee-ph 1.33.89, already carry PV-U1 and PV-U2. A scratch round trip set the three values on a device and read every combination back from METr and WUFI-Passive before any code changed | Moving both pins again, as PLAN.md says | Both releases were pinned by an earlier stage; a round trip, not the version numbers, showed it |
| PV-D21 | Change to PLAN.md, in PV-03: the export sets all three values on every device. The one that does not apply (an on-site Array's off-site kind, an off-site Array's on-site method) is 1, its first option | Leaving it unset, so PHX writes its own default | PHX writes an unset value differently to each target: an unset on-site method reaches METr as 1 (entered) and WUFI-Passive as 2 (the calculator), an unset kind METr as 2 and WUFI-Passive as 1. Set, both read the same. This changes PV-01's output for an entered Array: WUFI-Passive's `SelectionOnSiteUtilization` from 2 to 1, which is right, and METr's `ouPV`, which an on-site Array does not read, from 2 to 1 |
| PV-D22 | Change to PLAN.md, in PV-03: the program checks read a new `level` fact (`core`, `zero` or null) on `Certification::Program`, not whether the id ends in `_core` | Matching the id | `Certification::Program` and its contract say to read a program's facts, never to parse its id or label. Phius 2018 and 2015 are of neither level and ask for nothing |
| PV-D23 | In PV-03, Mechanical's requirement on Certification was already in place (since a Hot Water Heater's EF or UEF reads the grid factors), so PV-D13 changes no dependency. The photovoltaic export section now requires the Certification section, as the hot water export does | Adding the requirement again | `tests/mechanical_dependency_test.rb` already states the list |
| PV-D24 | In PV-03, the export section moves to version 2 and the Python section reads version 2 only; the record's schema stays 1. Its three new fields are optional, and a record with none reads as on site with an entered factor | A record schema 2 with a migration | Ruby and Python ship together, and the heat pump section did the same. Every stored PV-01 record stays valid; null clears a choice back to its default |
| PV-D25 | In PV-03, a new Array still starts on site with an entered factor, so on the default program, Phius 2021 CORE residential, it warns `mechanical.pv_utilization_method` until the calculator is chosen | Starting with the calculator | PLAN.md and the PRD start it so, and whether METr's calculator runs for the 2021 and 2024 programs is not settled (PV05). The warning says what to choose |
| PV-D26 | Change to PLAN.md, in PV-03: PV-03 merges with PV05 owed, on the conductor's brief while Ed is away. PV-D12 (100% for an off-site Array) and METr's calculator on the 2021 and 2024 programs stay unverified until PV05 runs | Holding the merge for PV05 | If PV05 fails, a follow-up sends N-4.2's factor for off-site Arrays or drops the calculator choice; nothing stored changes |
| PV-D27 | In PV-03, the report and the table show "Worked out in METr" and a blank Credited where METr credits the Array, and a Segment's credited total only when every factor is entered | Crediting production times 1.0 | A credit PH-Composer did not work out would read as a result |
| PV-D28 | Ed, 2026-12-24: neither PHX nor PH-Composer works around METr's PV problems. The production, factor, location and kind export as typed. `idCPH` waits for METr's answer too (Claude's reading of the decision, for Ed to confirm) | Multiplying the production by the factor or the N-4.2 share for METr; writing `idCPH` alone | They are METr's bugs, so they are documented and reported to METr's team ([report](metr-report/report.md)). `idCPH` alone would credit too much. The unpushed PHX branch `fix/metr-pv-credit` holds a failing test and is on hold |

## Not settled

Measured on 2026-12-24 ([evidence](../../../native-acceptance/evidence/photovoltaics-2026-12-24.md)), which answers the
first two points below. METr's calculator runs for 2021 and 2024. METr does not apply the off-site factors, so PV-D12 does
not hold, and it ignores a typed factor. PHX does not write `idCPH`, so METr gives an
exported Array no credit until someone opens the device's form and calculates again. Then it credits 100%. PV-D28 settles what
PH-Composer does about it.

- **Whether METr's calculator runs for the 2021 and 2024 programs.** Its help text speaks only of PHIUS+ 2015 and 2018.
  Row PV05 checks it. If it does not, a follow-up drops that choice and the factor is always typed.
- **Whether METr applies the off-site factors.** Its option list holds one for each kind, but no file has been loaded to
  see the result. If it does not apply them, 100% would give ZERO projects too much credit. PV-03 merged with row PV05
  owed (PV-D26); if it fails, a follow-up sends N-4.2's factor instead.
- **Whether Ed wants PV-U2's one changed path** (PV-D11). It is the same kind of change as OE-U2 in the opaque elements
  plan, though much narrower.
- **WUFI-Passive's option numbers.** A WUFI-made METr file shows that the on-site method has the same numbers in both.
  Location and off-site kind are assumed to. Opening a file needs a Windows machine.

# Multifamily lighting and plug loads: decisions

DATE: 2026-12-16
STATUS: Taken for Ed under his go of 2026-12-16. Each row is open to his veto.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#785](https://github.com/ph-composer/ph-composer-skp/issues/785)

| Id | Decision | Rejected | Why |
| --- | --- | --- | --- |
| MF-D1 | Implement N-7 from the Guidebook. Copy nothing that exists only in the workbook; the user types it | Porting the workbook; typing every result | N-7 publishes every formula an ordinary building needs. honeybee-ph already holds the dwelling formulas in public code |
| MF-D2 | Programs owns it, in `features/programs/multifamily/` | A new feature above Programs | Programs' export writes the single-family devices that must give way. A feature above it could not stop them without a new contract |
| MF-D3 | Loads are worked out and exported per Building Segment, once each, on one Room | One set for the whole Model | PHX makes one METr case per Segment, and each case needs its own loads. The formulas add up, so the Segments sum to the building. Two Rooms carrying one load doubled it in the trace |
| MF-D4 | Method is Automatic: more than one unit means Multifamily | A switch the user must find | Phius leaves no choice (1.4.2.6). The wrong devices would otherwise export without a word. This changes today's export of every multifamily Model |
| MF-D5 | Up to five loads: interior lighting, exterior lighting, garage lighting, plug loads, plug loads outside | One row per part, with the elevator apart, as some WUFI files have it | It is Phius's own list (1.4.4.8), plus a second plug load for what is outside the envelope. The parts are in the screen, the report and the workbook list |
| MF-D6 | The common-area type is stored on the Space, and a Zone in a Dwelling never counts as common | A type on the Zone; a type on the Program | The issue asks for it per Space, and one Zone can hold a corridor and a laundry. Dwellings are already sets of Zones |
| MF-D7 | A Space with no type counts 0 and gets a warning | Guessing from its name; blocking the export | A guess would look like a choice |
| MF-D8 | Days a year starts at 365 and can be typed | Asking for it | N-7 gives hours per day and leaves the days to the user. These rooms are open all year |
| MF-D9 | Pools, spas, pumps and gas appliances are typed as other loads | Building N-7's formulas for them | They are rare, and N-7 does not define whose bedrooms and area scale them. The Guidebook and the workbook also do not agree on every row |
| MF-D10 | Elevator energy comes from the ENERGY STAR guideline by units and stories served, for all elevators together. Where it says NA, the user types it | The workbook's handling of NA; a number per elevator | The guideline is a public EPA document and gives one total for the building. honeybee-ph already carries its values |
| MF-D11 | No garage lighting unless the user asks | Adding it, as the default Equipment Set does now | Phius does not require it (1.4.4.8), and many buildings have no garage |
| MF-D12 | Each Dwelling's interior fixtures follow its own Program, unless one number is typed for the Segment | A second number that can disagree with the Program | The Program already holds it. The workbook takes one percent for all units, so the list gives the one that produces the same total |
| MF-D13 | A typed result replaces the calculated one, with one source for all of them | A source per result; locking results | Typed results normally come from one workbook |
| MF-D14 | Exported devices carry 0 W for EnergyPlus. Each Room keeps a plain load for its own dwelling or common-area plug loads | The building's whole load in one Room | EnergyPlus would overheat that Room. PHX ignores plain loads in a residential Segment (proved) |
| MF-D15 | Whole kWh, rounded at export | Exact values | 1.4.4.8 asks for whole numbers, and the workbook shows them |
| MF-D16 | The private test reads the workbook's own saved results, extracted to JSON | Recalculating it with Excel | The same method already covers the heat pump estimator. No Excel, and nothing licensed in the repository |

## Changes during the build

| Id | Stage | Change | Why |
| --- | --- | --- | --- |
| MF-C1 | MF-01 | The rooms section claims both extensions in MF-01, not MF-02, and reads their rows without changing the export | A `required` payload no section claims blocks every export (`extension.unavailable`, measured on the MF-01 branch). Without the claims, one stored type or settings payload would stop a Model's export until MF-02 merged |
| MF-C2 | MF-01 | What the reads gather from the Model is its own file, `multifamily/reads.rb` | Keeps `loads.rb` and `workbook_list.rb` pure, as the plan asks |
| MF-C3 | MF-01 | The elevator table is honeybee-ph's numbers for the cells ENERGY STAR fills, and no value for its NA cells | honeybee-ph fills the NA cells with a neighbour's number, which MF-D10 rejects. The guideline PDF was not downloaded; the cells match the saved v24.0.2 workbook's own table |
| MF-C4 | MF-02 | The rooms section goes to version 4, not 2, and the set points section to 3 | The plan was written against an older rooms section; it was already at 3 when MF-02 began. The set points section carries the report's rows (MF-C5) |
| MF-C5 | MF-02 | The report reads each Segment's loads from the set points section: its record's `multifamily` and the result rows `multifamily_loads` | The report reads only the Python result, and the set points section is already the one record per Segment that the report reads |
| MF-C6 | MF-02 | A device record also carries `load`, and a Room `multifamily`, both written only in a Segment on Multifamily; conformance reads them | Conformance has to know which Rooms and devices are a multifamily Segment's. Writing them nowhere else leaves every one-unit Model's records as they were, apart from the two section versions |
| MF-C7 | MF-02 | The two Space checks, no type and a type in a Dwelling's Zone, are given in a Segment on Multifamily only | A type counts nowhere else, so a warning elsewhere would ask for work that changes no number |
| MF-C8 | MF-03 | The Common areas view lists every Zone, as every Zone view does. A Zone whose Spaces do not count says why on its row (In a Dwelling, Single-family, Not residential) and lists only its Spaces that still hold a type, in amber | The Zones table keeps the Zone rows; a view can hide one only under a column filter (`zoneMatch`), so it cannot leave Zones out. A kit hook to list fewer Zones would change every view's counts, headings and checks. Listing a typed Space in a Dwelling also gives the user the place to clear the type the export warns about |
| MF-C9 | MF-03 | `common_areas.list` gains each Space's `zone_path` and `defaults` (what a blank value follows), each Zone occurrence's `status` and sums, and each Segment's sums, and is published as the `ph_composer.programs.common_areas` snapshot section | The panel sums and works out nothing, so the placeholders and the Zone and heading sums come from Ruby. The list works out the method from the units alone, not each Segment's results. Offline on a synthetic 200-Zone Segment (160 Dwellings, 40 corridors): the occupancy and Spaces sections take 576 to 615 ms a refresh, 670 to 697 ms with this section, about 90 ms more |
| MF-C10 | MF-03 | Two unit quantities: `electricity_per_area` (kWh/m², kWh/ft² in IP) for a common area's plug loads, and `annual_energy` (kWh/yr in both) for the loads | N-7 gives plug loads per ft²; no quantity kept kWh per area in IP (irradiation and #781's `energy_per_area` read kBtu/ft²) |
| MF-C11 | MF-03 | Browser checks in light only, SI and IP | The panel has no dark theme (design system); the Foundation section's checks showed a dark scheme leaves it unchanged |
| MF-C12 | MF-03 | In the selection bar each choice applies at once, as every bar does; a type also carries the sensor choice the bar shows | "Together" in the PRD: one choice, one Undo step, with no Apply button the other bars lack |

## Not settled

- **How METr totals a user-defined load.** PHX writes the number to `enDrU1`, which METr's own field list names for
  both types. WUFI-Passive's METr export puts it in `enDrY`. PHX's row is expected to be right, but nobody has
  compared METr's result. Row MF05 does.
- **Whether a certifier wants plug loads outside the envelope as a second row.** 1.4.4.8 lists one plug load row, in
  conditioned space. It only matters for a building with an outdoor pool or similar.
- **Whether a newer workbook changes a number.** v24.0.2 is the version in hand. The screen names it, and the private
  test takes any version.

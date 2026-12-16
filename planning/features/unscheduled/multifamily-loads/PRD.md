# Multifamily lighting and plug loads: what it does

DATE: 2026-12-16
STATUS: Scoped
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#785](https://github.com/ph-composer/ph-composer-skp/issues/785)

Phius section numbers are the 2024 Certification Guidebook v25.1.0: 1.4.2.6 (pp. 49-53), 1.4.4.8 (pp. 75-78) and
N-7 (pp. 214-219). "The workbook" is the Phius Multifamily Lighting & Misc Load Calculator, v24.0.2.

## The job

Phius requires the workbook for every project with more than one dwelling unit (1.4.2.6), and wants its results
entered as user-defined annual loads (1.4.4.8). Today PH-Composer writes its single-family devices for such a
building. The consultant fills in the workbook by hand, types the results into custom devices, and does it again
when an area or a unit changes. They want the loads to follow the Model, to see where each number comes from, and to
fill in the workbook from one list.

## When it applies

Each residential Segment has a **Method**:

| Method | Effect |
| --- | --- |
| Automatic (the default) | Multifamily when the Segment's Dwellings hold more than one unit, otherwise single-family |
| Multifamily | The loads below |
| Single-family | Today's devices, unchanged |

A duplex or a row of townhouses modelled as one Segment per house needs Multifamily chosen on each, because each
Segment alone holds one unit. A check says so.

## What is calculated and what is typed

N-7 publishes the formulas and the common-area table as text, so PH-Composer implements them from the Guidebook.

| Part | Source | From the Model |
| --- | --- | --- |
| Dwelling plug loads, interior lighting, exterior lighting | N-7 formulas; three of them are already in honeybee-ph | Units, bedrooms and iCFA of each Dwelling |
| Garage lighting by dwelling unit | N-7 formula | Units |
| Common-area lighting: hours and W/ft² for nine room types | N-7 table | iCFA of each Space with a type |
| 10% lighting reduction for occupancy sensors | N-7 | A choice per Space |
| Common office and workout room plug loads | N-7 table | iCFA of those Spaces |
| Outdoor stairs, outdoor walkways and open parking: hours and W/ft² | N-7 table | Nothing; the area is typed |
| Elevator energy | N-7 points to the ENERGY STAR Multifamily New Construction Simulation Guidelines, Version 1 Rev. 01, section 3.11.3 (p. 41), which publishes the table | Units, and stories served |

These have no published number PH-Composer can use, so the user types them:

| Typed value | Why |
| --- | --- |
| Elevator energy where ENERGY STAR gives "NA" (7 or more stories with 20 units or fewer, 21 or more with 50 or fewer) | What the workbook uses there is only in the workbook |
| Hours and W/ft² for an interior stair, or any other room outside the nine types | N-7 has no row for it. The user may also choose Indoor corridor |
| W/ft² after the corridor occupancy sensor calculator | A separate Phius workbook |
| Pools, spas, well pumps, gas fireplaces, grills and lamps | N-7 publishes formulas, but does not say whose bedrooms and area go into their scale factor (MF-D9) |
| Dormitory loads | N-7's dwelling formulas are written for bedrooms, not beds |
| The workbook version submitted | Only the user knows it |

## Screen 1: Building Segment settings, Lighting and plug loads

A section after Occupancy (`order: 25`), in the dialog's existing parts. On a non-residential Segment it shows one
line: "For residential Building Segments." On a single-family one it shows **Method** and one line saying why.

1. **Method.** A select with the three choices.
2. **High-efficacy fixtures.** Interior, Exterior, in percent. Interior blank follows each Dwelling's Program.
   Exterior starts at 100%.
3. **Garage lighting.** Not included (the default), or By dwelling unit, with its own percent. Help: "Phius does not
   require garage or parking lighting in the model (1.4.4.8)."
4. **Elevators.** None (the default) or Yes. With Yes: **Stories served**, blank for the Segment's number of floors,
   and **Energy**, kWh/yr for all of them together, blank for the ENERGY STAR value. An elevator that two Segments
   share goes on one of them, with its energy typed, because the ENERGY STAR value reads that Segment's units only.
5. **Areas with no Space.** A short list with **Add area**: type (Elevator cab, Outdoor stairs, Outdoor walkway, Open
   parking), name, area.
6. **Other loads.** A list with **Add load**: name, kWh/yr, In conditioned space, and where the number comes from.
7. **Results.** Five rows: Interior lighting, Exterior lighting, Garage lighting, Plug loads, Plug loads outside.
   Each is a number field in kWh/yr. Blank follows the calculation and shows it as the placeholder; a typed number
   replaces it. Under each row, its parts, for example: "Dwellings 18,400, common areas 9,300, elevator cabs 1,100".
8. **Source of typed results.** One text field, shown once a result is typed.
9. **Basis.** "Guidebook v25.1.0, N-7. Compared with workbook v24.0.2." and a text field, **Workbook submitted**.
10. **Copy for the workbook.** Copies the list below, as **Copy for the estimator** does for heat pumps.

A value that cannot be worked out has the placeholder "Enter" and its reason, for example: "Dwelling 3B has no
bedrooms." While the read runs the placeholders say "Working out".

## Screen 2: Zones tab, Common areas view

A new Zone view after Programs (`order: 35`). It lists the Zones that are in no Dwelling, in Segments that use the
Multifamily method, with their Spaces beneath.

| Column | Space row |
| --- | --- |
| Common area | A select: Central restroom, Common laundry, Common mail, Common office, Elevator, Equipment room, Indoor corridor, Multi-purpose, Workout room, Other |
| Occupancy sensor | Yes or No |
| iCFA | Read only |
| Hours a day, Days a year, Lighting power, Plug loads | Number fields. Blank follows N-7, and 365 days. Other needs hours and lighting power typed |
| Lighting, Plug loads, kWh/yr | Read only |

Checked Spaces take a type and a sensor choice together from the selection bar, in one Undo step. A Space with no
type is amber. Zone and Segment rows show sums.

Help on the type column: "The Guidebook lists no interior stair. Use Indoor corridor, or Other with your design's
numbers. Put a common kitchen's refrigerator in the Zone's Equipment Set (N-7)."

## Results

- Interior lighting = Dwellings + typed Spaces + elevator cabs.
- Exterior lighting = Dwellings + outdoor areas.
- Plug loads = Dwellings + office and workout rooms + elevators + other loads inside.
- Garage lighting and Plug loads outside stand alone.

Numbers are whole kWh, as 1.4.4.8 asks. A result of 0 exports no load.

## What it does to devices already there

In a Segment on the Multifamily method the export leaves out every Phius single-family lighting and plug load device,
from Equipment Sets and from the Program's lighting. Appliances stay. The Sets themselves do not change, so
switching back restores today's export. A custom lighting or plug load device in a Set still exports, with a warning
that it may count twice.

## The workbook list

In the workbook's own tabs and order, in ft², one line per entry, ready to paste or read across:

| Tab | Values |
| --- | --- |
| Dwelling Units | Unit method, Multifamily. Per unit type: name, iCFA of one unit, units, bedrooms in one unit. Percent of high-efficacy fixtures, interior and exterior |
| Default Common Areas | Stories above grade, stories served by elevator. Per Space: space type, number, name, occupancy sensor, multiplier 1, iCFA. An Elevator row whenever the Segment has elevators, with area 0 when no cab area is entered |
| Custom Common Areas | Used in place of the Default tab when any Space is Other or has a typed number: the space types with days, hours, lighting power and plug loads, then the rooms |
| Exterior Lights & Yard | Outdoor areas and other loads: type, name, inside the envelope or not, area or kWh. Custom method whenever there is one, or garage lighting is not included |

- Dwellings with the same bedrooms and the same iCFA to 1 ft² are one unit type.
- Common areas are never grouped with the multiplier: v24.0.2 does not apply it to every result.
- Then the five results to compare, each marked calculated or typed, and the differences to expect: a typed result,
  an elevator energy typed over, garage lighting left out.

## Checks

All are warnings on the Export tab from `ph_composer.programs.export_preflight`. None blocks export.

| Code | When | Message says |
| --- | --- | --- |
| `programs.multifamily_common_area_missing` | A Space in no Dwelling has no type | Choose one in the Common areas view; it exports with no lighting or plug loads |
| `programs.multifamily_value_missing` | A result cannot be worked out | Which value and why; that load is left out of the export |
| `programs.multifamily_common_area_in_dwelling` | A Space with a type is in a Dwelling's Zone | It counts as part of the Dwelling; clear the type or take the Zone out |
| `programs.multifamily_no_source` | A typed result has no source | Say where the number comes from |
| `programs.multifamily_custom_device` | An Equipment Set used there has a custom lighting or plug load device | It may count twice |
| `programs.multifamily_one_unit_segments` | Two or more residential Segments hold one unit each with Method on Automatic | If they are one building, choose Multifamily on each |

The export report gets a **Lighting and plug loads** table: per Segment the method, the five loads, whether each was
calculated or typed, the typed source, the basis and workbook version, and a building total.

## Agent access

- `ph_composer.programs.multifamily_loads.get`: one Segment's settings, results with their parts and missing values,
  and the workbook list.
- `ph_composer.programs.common_areas.list` and `ph_composer.programs.common_areas.assign`: each Space's type and
  values, and the change to many Spaces in one step.
- Segment settings are written by the existing `ph_composer.zones.save_segment_settings`, namespace
  `ph_composer.programs.multifamily_loads`.

## Out of scope

- Filling in or producing the workbook file.
- The Phius non-residential lighting calculator, and the non-residential part of a mixed-use building.
- Dormitories, beyond typing the results.
- Working out lighting power from a fixture schedule.
- The workbook's ventilation columns.
- A PH-Composer WUFI-Passive exporter (#764).

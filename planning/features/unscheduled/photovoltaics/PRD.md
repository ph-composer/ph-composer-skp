# Photovoltaic systems: what they do

DATE: 2026-12-16
STATUS: Scoped
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#776](https://github.com/ph-composer/ph-composer-skp/issues/776)

Phius section numbers are the 2024 Certification Guidebook v25.1.0: 1.4.4.14 (pp. 102-109) and N-4 (pp. 210-213).

## The job

The consultant has an array size from the solar designer and an annual production from PVWatts. Phius CORE credits the
part of it used on site as it is produced; Phius ZERO needs renewables to reach its limit (N-4.1). They want to enter
each array once with its source, and find it in METr after import. Today they add it by hand in METr each time.

## Screen: Mechanical, Photovoltaics

A new subtab after Electric Heating (`order: 70`) with one table, built like Pumps. **+ New Array** asks for a name.

| Column | Meaning | Starts as |
| --- | --- | --- |
| Name | The array's tag | Asked |
| Building Segment | The Segment that gets the production. A select, with None | The Model's default Segment |
| Capacity | kW, as in the array's nameplate rating | Blank |
| Annual production | kWh/yr, total, before any utilization factor | Blank |
| Location (PV-03) | On-site or Off-site | On-site |
| Utilization (PV-03) | On-site: Enter a factor, or PV utilization calculator. Off-site: Owned by the project, Community, Virtual power purchase agreement, Renewable energy certificates | Enter a factor |
| Utilization factor | The share of production credited, 0 to 100%. Only for Enter a factor | Blank |
| Credited | Production times factor, read only. Blank when METr works it out | |
| Manufacturer, Model, Notes, Source | As other equipment; Manufacturer and Model can be hidden | Blank |

Edit, Duplicate and Delete work as for a Pump. A duplicate goes to the same Segment. Delete takes the array out of its
Segment in the same Undo step.

Help on the columns:

- Annual production: "The yearly total from PVWatts. Keep the PVWatts report; Phius asks for it."
- Utilization factor, until PV-03: "CORE residential: the result of Phius's PV utilization calculator, then
  choose that option in METr. CORE non-residential: 75%, or the factor Phius gave you. ZERO on-site: 100%." (1.4.4.14, N-4.2)
- Utilization: "PV utilization calculator: METr works out the factor. Phius asks for it for CORE residential."

Nothing comes from the Model. Production and factor are typed, as the issue asks.

## Several arrays, several Segments

A Segment can have any number of arrays, and each exports as its own device. An array belongs to one Segment. When one
array serves two Segments, enter two arrays and divide the production between them.

## What METr shows

One "Photovoltaic / RES" device per array, named with its capacity and manufacturer, as 1.4.4.14 asks: "Roof south
(50 kW, Maker)". A name that already holds "kW" is left as typed.

## Checks

On the Export tab, from `ph_composer.mechanical.preflight`.

| Code | Blocks | When | Message says |
| --- | --- | --- | --- |
| `mechanical.pv_incomplete` | no | Production is blank or 0, or the factor is blank while it is needed | What to enter; the array is left out of the export |
| `mechanical.pv_capacity_missing` | no | Capacity is blank | Phius wants the capacity in the name; the array still exports |
| `mechanical.pv_unassigned` | no | The array has no Segment, or its Segment exports no Zone | Choose a Segment; the array is left out |
| `mechanical.pv_across_segments` | yes | Two Segments name one array | It would count twice; choose one |
| `mechanical.pv_offsite_core` (PV-03) | no | An off-site array in a Segment on a Phius CORE program | CORE takes on-site renewables only (1.4.4.14) |
| `mechanical.pv_utilization_method` (PV-03) | no | An on-site array's method is not the one Phius asks for: the calculator for CORE residential, an entered factor for CORE non-residential and ZERO | Which to choose (1.4.4.14) |

The export report gets a **Photovoltaics** table: Segment, name, capacity, production, location, utilization, factor
and credited production, with a total of production per Segment.

## Agent access

- `ph_composer.mechanical.photovoltaics.list`, `.all`, `.create`, `.update`, `.duplicate`, `.delete`, as for Pumps.
- `ph_composer.mechanical.photovoltaics.assign`: an array and a Building Segment, or null for none.

## Out of scope

Batteries, solar thermal, drawn panels, working out production from tilt and shading, and wind or other renewables
under their own name. An array split between Segments by a percentage. Phius's utilization curve, which stays in its
workbook and in METr.

# Release note: METr results that change after 0.2.0a5

DATE: 2026-12-23
STATUS: Complete. Published in the notes of 0.2.0a6 on 2026-12-30.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: [#941](https://github.com/ph-composer/ph-composer-skp/issues/941), which asked for the Honeybee-PH 2.0 part

At the host check of the next release, paste everything below the line into the GitHub draft, above "Install"
([release steps](../../docs/DEVELOPMENT.md#release-steps)). It compares with 0.2.0a5, the last public release, so it
covers more than [PR #942](https://github.com/ph-composer/ph-composer-skp/pull/942). Update it if a later merge changes
an export, then archive it once the release is published.

What each part rests on:

| Basis | Claims |
| --- | --- |
| Each version's copy of the synthetic test Models, exported by 0.2.0a5 (`PHX 1.61.9`) and `1aaad8f1` (`PHX 2.1.3`), METr files compared | Source energy for Phius 2021 and 2018, CO2e, demand recirculation, thermal bridges, fans, dehumidification, summer bypass at **Always**, multifamily loads, occupants, shading, shared Faces, `q50` |
| [Contracts](../../context/CONTRACTS.md), the API change list and PHX source only | Heat pump share beside electric heaters, recirculation hours, Phius 2015 and 2024 factors, summer bypass at the other settings |
| Calculated in METr | Daily exhaust, 11.8 to 5.9 cfm ([evidence](../native-acceptance/evidence/honeybee-ph-2-2026-12-22.md)) |
| Arithmetic from the factors | Source energy up about 2% and 56% |
| [Honeybee-PH 2.0 guide](https://docs.passivehousetools.com/honeybee-ph/migrating-to-2/) | What an older Honeybee-PH does with the new HBJSON |

---

## METr results that change

An unedited Model can give different METr results in this release than in 0.2.0a5. Keep the METr file from your last export, export again, and compare the two before you use the new results. The settings named below are in each Building Segment's settings unless the note says otherwise.

### Every Model

- **Source energy.** Earlier alphas sent METr a grid electricity factor of 1.8 whatever the Phius program. A Building Segment in the United States now sends its own program's factor: 2.014 for Phius 2024 (new in this release), 1.832 for Phius 2021 and 2.8 for Phius 2018. Phius 2015 stays at 1.8. For an all-electric building, source energy goes up by about 2% under Phius 2021 and 56% under Phius 2018. For a site outside the United States, enter your own factor.
- **CO2e.** The factor for wood drops from 53.4 to 50.0 g/kWh. Natural gas, LPG and grid electricity change by less than 0.02 g/kWh.
- **Hot water.** Earlier alphas always sent METr demand recirculation turned on. It is now on only if a trunk has **Demand recirculation** checked.

### Models with these items

| If your Model has | 0.2.0a5 sent METr | This release sends |
| --- | --- | --- |
| A thermal bridge with a quantity other than 1 | Its length once | Length × quantity |
| Several kitchen hoods in one Building Segment, or several dryers | One row for each | One row for all the hoods and one for all the dryers, at the average flow of one fan |
| A user-defined exhaust fan with a quantity above 1 | One fan's flow | Flow × quantity |
| A heat pump that cools | No dehumidification | Dehumidification at a COP of 1.2. You can change the COP or turn it off |
| A heat pump and electric heaters in one Building Segment | The heat pump at 100% of the heating, on top of the heaters | The heat pump at what the heaters leave of 100%, or the share you enter |
| Ventilators | A summer bypass, whatever the setting | No summer bypass if **Summer heat recovery** (was **Summer bypass**) is **Always**, the default |
| Recirculation pipes that average a fraction of an hour a day | The hours rounded down | The hours rounded to the nearest hour |
| A residential Building Segment with more than one dwelling unit | Phius single-family lighting and plug loads | Phius multifamily lighting and plug loads. To go back, set **Method** to **Single-family** under **Lighting and plug loads** |
| A non-residential Building Segment | 0 occupants | The 24-hour average number of occupants, from its Programs |

Check these three before you export:

- **Electric heaters** start at 100% coverage, which now leaves the heat pump nothing. Enter each heater's real share in the Electric Heating table.
- **Ventilators with a summer bypass** need **Summer heat recovery** set to one of the two bypass options.
- **Hoods and dryers.** METr uses its own run time for every hood and dryer row, so two hoods used to count as two hoods running full time. In our test Model with two hoods and two dryers, daily exhaust went from 11.8 to 5.9 cfm.

### Models with several Building Segments

- Each Building Segment is now shaded by the exterior Faces of the others.
- A Face shared by two Building Segments no longer counts as envelope area when both are included in certification. If you entered the airtightness as `n50`, the same leakage is spread over a smaller area and `q50` goes up. In one test Model it went from 0.066 to 0.078 cfm/ft² (1.20 to 1.42 m³/h·m²). A `q50` you entered does not change.
- New setting: uncheck **Included in Passive House certification** to leave a Building Segment out of METr. It still shades the others. A Face shared with it stays in their envelope area, with the same indoor conditions on its other side. At least one Building Segment must stay checked to export a METr file.

## HBJSON in Rhino and Grasshopper

HBJSON files from this release need Honeybee-PH 2.0 or later. Anyone you send one to must [update Honeybee-PH](https://docs.passivehousetools.com/honeybee-ph/migrating-to-2/) first. An older version shows an error and does not load the PH data. The file itself is not damaged.

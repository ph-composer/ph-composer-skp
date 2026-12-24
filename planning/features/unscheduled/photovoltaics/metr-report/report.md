# METr: photovoltaic credits are missing or too high

**To:** the METr development team, C3RRO  
**From:** Ed May, BLDGTYP  
**Date:** December 24, 2026  
**Version tested:** METr v.1.98/2.75, `metr.c3rro.com`, December 24, 2026

## Summary

We found five problems in how METr handles a Photovoltaic / RES device. Four of them change the source energy result, and METr shows no error or warning about PV. The attached files let you repeat all five. Each test takes about a minute.

| | Problem | What METr does | What we expected |
| --- | --- | --- | --- |
| 1 | The same file gives two answers | Load and calculate: source energy is 3147. Load it again, click the PV device, then calculate: it is 1939 | One answer, or an error that says what is missing |
| 2 | Off-site factors are not applied | Every off-site type is credited at 100% | 75%, or 20% for RECs |
| 3 | The utilization factor is ignored | 0.75 in the file is credited at 100%, and the form has no field for it | 75% |
| 4 | Location and PH case are missing from the PV form | The user cannot choose Off-site or see the setting | Both rows visible |
| 5 | Off-site energy counts on CORE 2024 | Credited at 100% | No credit |

Problems 2, 3 and 5 make a building look better than it is. On a ZERO project, a purchase of RECs earns five times the credit Phius allows.

## The test model

One small synthetic building with 5 occupants and no client data. The files differ only in the PV device, except where this report names another program or building type. Unless noted, the program is PHIUS ZERO 2024 and the building is residential.

- Annual PV production: 3,000 kWh
- Grid electricity source energy factor: 2.014
- Source energy with no PV: **3147 kWh/person yr** (file 1)

A full credit is 3,000 x 2.014 / 5 = 1,208 kWh/person yr, so the result with a 100% credit is 3147 - 1208 = **1939**. The other expected values follow the same way:

| Share credited | Expected source energy, kWh/person yr |
| --- | ---: |
| 100% | 1939 |
| 75% | 2241 |
| 20% | 2905 |
| 0% | 3147 |

A PV device made in METr with its own controls gives exactly 1939, so the on-site calculation itself is right. The PV utilization calculator also gives a credit: about 75% on CORE 2024 in this model (file 9).

To run any test: **Project > Locally > Load**, choose the file, and press **Calculate mean month shading**. METr then calculates the case. Read **Source energy** under Results. METr shows warnings about this simple model's loads and ventilation. None of them mentions PV.

## Problem 1: the same file gives two answers

**Severity: high.** A PV system can be silently left out of the result.

**Steps**

1. Load `2-pv-without-idCPH.json` and calculate. Source energy is **3147**, the same as with no PV. METr shows no error or warning about the device.
2. Load the same file again. This time open **Systems > System1** and click **Dev.4 (Photovoltaic / RES)** before calculating. Change nothing.
3. Calculate. Source energy is now **1939**.

![Problem 1. The same file, calculated without (left) and with (right) one click on the PV device.](img/problem-1.png)

**Cause.** The PV device in this file has no `idCPH` key, which is the PH case the device belongs to. METr's own **New** button sets it. A loaded file that lacks it is accepted as it is, and the calculation then skips the device. Opening the device's form fills in the value (`setPHCase` in the front-end file `FHVACdevPH`). So looking at a device changes the result.

If the user opens the form after calculating, METr fills in `idCPH` but keeps showing 3147. **Check data** stays greyed out, so nothing tells the user that the result is out of date.

File 3 is file 2 with `"idCPH": 1` added and nothing else changed. It gives 1939 without opening the form.

This can affect files from WUFI-Passive too. The PV device in a METr file that WUFI-Passive exported for us has no `idCPH` either.

**Requested fix.** When a file is loaded, assign a PV device with a missing or invalid `idCPH` to the first PH case, as the form already does. If you prefer not to assign it, report an error that names the device.

## Problem 2: off-site factors are not applied

**Severity: high.** Source energy is too low on ZERO projects with off-site renewables.

Table N-4.2.0 in the Phius 2024 Certification Guidebook (v25.1.0) reduces off-site energy on ZERO projects. METr's own list of off-site types (`ouPV`) already holds the same four factors. The calculation does not use them.

| Off-site type | File | Factor in Table N-4.2.0 and in METr's list | Expected | METr |
| --- | --- | ---: | ---: | ---: |
| Directly owned | 4 | 0.75 | 2241 | **1939** |
| Community | 5 | 0.75 | 2241 | **1939** |
| Virtual power purchase agreement | 6 | 0.75 | 2241 | **1939** |
| RECs | 7 | 0.20 | 2905 | **1939** |

**Steps.** Load any of files 4 to 7 and calculate. Then open the PV device. The form shows the off-site type under Utilization. The Utilization factor under Intermediate results (`Uf`) stays blank for a device loaded from a file, even though METr has credited it.

We saw the same result with a device made in METr instead of loaded from a file. We set `sitePV` to 2 and `ouPV` to 4 in the page's data, because the form has no Location field (problem 4). METr showed a Utilization factor of 1 and credited it at 100%.

![Problem 2. RECs credited in full. Left: loaded from file 7. Right: a device made in METr, which also shows the factor METr used.](img/problem-2.png)

**Requested fix.** Multiply the production by the factor for the chosen type, and show that factor under Intermediate results.

## Problem 3: the utilization factor is ignored

**Severity: medium.** This may be a question about intent. Please see question 2 below.

METr's help text for Utilization factor (`sUtilPV`) says the fraction "is multiplied by the annual total and the grid electricity factor". It is not.

This matters most for CORE non-residential buildings, where the Guidebook uses 0.75 as the standard factor. Files 10 to 12 are a small non-residential building on PHIUS CORE 2024, with Onsite utilization set to User defined and 1,000 kWh of PV:

| File | `sUtilPV` | METr source energy, kBtu/ft²yr |
| --- | ---: | ---: |
| 10 | No PV | 63.55 |
| 11 | 1.00 | 41.65 |
| 12 | 0.75 | **41.65** |

The factor changes nothing. File 12 should give 47.13.

The form has no field for `sUtilPV` either. With User defined, the user can type the production but not the factor.

![Problem 3. A non-residential CORE case with a factor of 0.75, credited in full.](img/problem-3.png)

**Requested fix.** Show an editable `sUtilPV` when User defined is chosen, and use it in the calculation. If the user is meant to reduce the production by hand instead, say so in the help text.

## Problem 4: Location and PH case are missing from the PV form

**Severity: high.** A user cannot enter an off-site system in METr.

METr defines two settings for a PV device that never appear on its form: Location (`sitePV`, On-site or Off-site) and PH case assignment (`idCPH`).

**Steps.** Load file 1. Open **Systems > System1**, press **New**, and set the new row's type to **Photovoltaic / RES**. Open the new device. The form shows only Name, Onsite utilization, the production and the Utilization factor result. There is no Location row, although off-site systems are allowed on ZERO.

![Problem 4. A PV device made in METr on PHIUS ZERO 2024. There is no Location or PH case row.](img/problem-4.png)

**Likely cause.** In `FHVACdevPH`, `createDataTables` builds the table with the Location row and then calls `createsubTables`. That builds the utilization table through the same `createMainTable` function, which first deletes the table already there. Only the last table is left. The PH case row is lost the same way: `cvOs` adds it just before `createDataTables` runs.

**Requested fix.** Keep the earlier rows when the utilization row is added.

## Problem 5: off-site energy counts on CORE 2024

**Severity: medium.**

Phius CORE credits on-site renewable energy only. For PHIUS+ 2018 Core and PHIUS CORE 2021 (`certCri` 5 and 7), METr's form code sets Location to On-site. PHIUS CORE 2024 (`certCri` 9) is not in that check.

File 8 is a CORE 2024 case with off-site RECs. METr credits it at 100% and gives **1939**. The expected result is 3147.

The check is also only in the form. File 14 is the same case on CORE 2021. METr credits the RECs when the file is loaded and calculated, and gives 1764 instead of 2863. Opening the PV device then changes it to On-site without telling the user, and an on-site device is credited.

![Problem 5. Off-site RECs credited in full on PHIUS CORE 2024.](img/problem-5.png)

**Requested fix.** On every CORE program, give an off-site device no credit in the calculation and show a message. Adding `certCri` 9 to the existing form check would not be enough, because it would turn the off-site device into an on-site one.

## What we did not test

- We used one simple model and one METr version.
- The causes named under problems 1, 4 and 5 come from reading the front-end script in the browser. The calculation runs on your server, so we could not look for the cause of problems 2 and 3.
- We did not check the PV utilization calculator's result against Phius's own calculator.

## Questions

1. Should software that writes METr files always include `idCPH` on a PV device? Do other device types need it?
2. With User defined, should METr apply `sUtilPV`, or should the user multiply the production by it first? Guidebook section 1.4.4.14 describes the second method for CORE non-residential buildings.
3. Is there a description of the METr file format that we could work from?
4. When you have a fix, which version will it be in? We will run the same files again and send you the results.

## Attached files

Every file calculates with no errors. METr shows warnings about this simple model, and none mentions PV.

| File | Program | PV device | METr source energy | Expected |
| --- | --- | --- | ---: | ---: |
| `1-no-pv.json` | ZERO 2024 | None | 3147 | 3147 |
| `2-pv-without-idCPH.json` | ZERO 2024 | On-site, no `idCPH` | 3147 or 1939 | 1939 |
| `3-pv-with-idCPH.json` | ZERO 2024 | On-site | 1939 | 1939 |
| `4-offsite-owned.json` | ZERO 2024 | Off-site, directly owned | 1939 | 2241 |
| `5-offsite-community.json` | ZERO 2024 | Off-site, community | 1939 | 2241 |
| `6-offsite-virtual-ppa.json` | ZERO 2024 | Off-site, virtual PPA | 1939 | 2241 |
| `7-offsite-recs.json` | ZERO 2024 | Off-site, RECs | 1939 | 2905 |
| `8-core-2024-offsite-recs.json` | CORE 2024 | Off-site, RECs | 1939 | 3147 |
| `9-core-2024-calculator.json` | CORE 2024 | On-site, PV utilization calculator | 2240 | Not checked |
| `10-core-nonres-no-pv.json` | CORE 2024 | None | 63.55 | 63.55 |
| `11-core-nonres-factor-1.00.json` | CORE 2024 | On-site, factor 1.00 | 41.65 | 41.65 |
| `12-core-nonres-factor-0.75.json` | CORE 2024 | On-site, factor 0.75 | 41.65 | 47.13 |
| `13-core-2021-no-pv.json` | CORE 2021 | None | 2863 | 2863 |
| `14-core-2021-offsite-recs.json` | CORE 2021 | Off-site, RECs | 1764 | 2863 |

Source energy is in kWh/person yr, except files 10 to 12, which are in kBtu/ft²yr. CORE 2021 uses a grid factor of 1.832, so its results differ from the others.

# Honeybee-PH 2.0.3 and PHX 2.1.3 in SketchUp 2026, METr and Rhino (`MU01`)

On 2026-12-22, [PR #942](https://github.com/ph-composer/ph-composer-skp/pull/942) passed its host sitting on SketchUp 26.1.188 (macOS, Ruby 3.2.2). The same Models were exported with `main` and with the PR build, and every METr value was compared. Case `MU01` was rerun on the PR build with a new assertion: METr is blocked when no Building Segment is certified. Raw Models, exports and screenshots stay under gitignored `_private/host/pr-942-2026-12-22/`.

## Builds

| | Commit | Build | Pins | RBZ SHA-256 |
| --- | --- | --- | --- | --- |
| Before | `2b0c7c4094b3` (`main`) | `a87a1d8c47e3` | `honeybee-ph 1.33.92`, `PHX 1.61.31` | `3faa8a47...` |
| After | `b2b89e78313e` (PR head, a branch commit) | `5496d19b618c` | `honeybee-ph 2.0.3`, `PHX 2.1.3` | `530afd49...` |

Each installed build matched its RBZ file for file (`1,047` and `1,048` files, `0` mismatches, `0` extras), and each export run read the build back from its own SketchUp process.

## Export time at 200 Zones

A synthetic Model of 200 Zones, with an Assembly on every Face, 200 Window Units, 200 Spaces and four sets of mechanical systems. Time from the export call to the finished files, three METr exports in one process:

| Build | Export 1 | Export 2 | Export 3 |
| --- | ---: | ---: | ---: |
| Before | `10.1 s` | `10.1 s` | `10.2 s` |
| After | `10.0 s` | `9.8 s` | `9.9 s` |

The Building Segment and the mechanical systems are now written once and shared by the 200 Rooms, at no cost in time. This Model has no foundation interface.

## One real project, before against after

A copy of one real project (27 Zones, hot water piping and ERV ducts; no fans or thermal bridges). Every value in the two METr files is equal except:

| Difference | Reason |
| --- | --- |
| Export date | Time of the run |
| One CO2 factor, `53.4289` to `50.0` g/kWh | PHX's default for wood now follows the Phius CORE and ZERO modeling protocol v1.1 ([PH-Tools/PHX#273](https://github.com/PH-Tools/PHX/pull/273)) |
| Running IDs of vertices and ducts | Renumbered. All `1,402` vertices, `388` polygons and `38` ducts are otherwise the same |

The 200-Zone Model differs only in the date and the CO2 factor. So does the `both-certified` export below, compared with the file accepted in the [2026-12-20 run](issue-768-mixed-use-2026-12-20.md).

## Changed behavior

Read from the METr files of the mixed-use fixture with two kitchen hoods, two dryers and one `8 m` thermal bridge of quantity 3 added to `Apt 1`:

| | Before | After |
| --- | --- | --- |
| Thermal bridge length | `8.0 m` | `24.0 m` |
| Exhaust rows in `Apartments` | Hoods `200` and `400`, dryers `150` and `250 m³/h` | `Kitchen Hoods (2)` `300 m³/h`, `Dryers (2)` `200 m³/h` |

With `Retail` not certified, the METr file holds one case, `Apartments`. The shared `36.00 m²` exports at code `-3`, and `Retail Shading` (`72.0 m²`) is still there. The HTML Export report lists the pair as `Apartments / Retail (not certified)`, `Included`.

## `MU01` in SketchUp

Panel clicks were native background clicks. Undo and Redo were `Cmd+Z` and `Cmd+Shift+Z` sent to the document window. State was read back through the host bridge in separate calls.

- **Settings:** **Included in Passive House certification** was checked on `Retail`, with the note that a non-certified Building Segment gets no METr or WUFI-Passive case of its own.
- **Uncheck and Save:** `Retail settings saved.` and the `Not certified` tag appeared (`certified: false`, revision 2).
- **Undo, then Redo:** one `Undo Change Building Segment Settings` cleared the tag (`certified: true`, revision 3). Redo restored it (`certified: false`, revision 4).
- **No Segment certified:** the Export tab disabled **Export METr**, gave the reason and left **Export HBJSON** enabled. An export started through the API was refused and wrote no file. `Apartments` was uncertified through the bridge as setup.

## Rhino

The format 2 HBJSON files of the real project and the mixed-use Model opened with **HB Load Objects** in Rhino 8 and Grasshopper, with no error or warning. `HB Visualize All` drew `204` objects (27 Rooms and 177 shades) and `3` Rooms. Read through Rhino's IronPython 2.7, the hot water, ventilation and Space counts matched the files, and the thermal bridge kept quantity `3`. The `honeybee_ph` files in the Ladybug Tools installation on this Mac are byte for byte those of the shipped `2.0.3` wheel, though its package metadata still says `2.0.0`. The path Rhino loaded them from was not read. The pip `2.0.0` release was not tested.

## METr v.1.98/2.75

Codex (`gpt-6.3-astra`, `node_repl` + `@oai/sky`) loaded the files in Vivaldi with **Store & Sync in the cloud** unchecked. The recorded values were then checked against the exported files and a sample of the screenshots. No model value was edited and nothing was saved. **Calculate mean month shading** and **Check data** were the only calculations started. Every case calculated with `0` errors.

| | Both certified: `Apartments` | Both certified: `Retail` | `Retail` not certified: `Apartments` | Real project |
| --- | ---: | ---: | ---: | ---: |
| Errors / warnings | `0` / `6` | `0` / `6` | `0` / `6` | `0` / `4` |
| Shared separation, outer side | `Zone 1: Apartments` | `Zone 1: Retail` | `Space with the same conditions` | |
| All components [ft²] | `1550.0` | `1162.5` | `1937.5` | |
| `q50` [cfm/ft²] | `0.039` | `0.0328` | `0.0312` | |
| Heating demand [kBtu/ft²yr] | `4.94` | `2.43` | `4.94` | |
| Cooling demand [kBtu/ft²yr] | `16.16` | `15.58` | `16.16` | |
| Heating load [Btu/hr ft²] | `8.58` | `6.16` | `8.71` | |
| Cooling load [Btu/hr ft²] | `7.93` | `6.45` | `8.07` | |
| Site energy [kBtu/ft²yr] | `62.67` | `31.55` | `62.67` | |
| Source energy | `3147 kWh/Person yr` | `63.55 kBtu/ft²yr` | `3147 kWh/Person yr` | |

- Every mixed-use value in this table equals the [2026-12-20 run](issue-768-mixed-use-2026-12-20.md). The one intended difference is that the second file now lists a single case, `Apartments`, with `Retail Shading` among its remaining elements.
- The real project's results are left out here. They were not calculated from its `before` file, whose only different value is the CO2 factor for wood.

The mixed-use Model with fans and a thermal bridge, `Apartments`, before against after:

| | Before | After |
| --- | ---: | ---: |
| Thermal bridge length [ft] | `26.247` | `78.74` |
| Exhaust rows | `4` | `2` (`176.573` and `117.716 cfm`) |
| Total daily exhaust [cfm] | `11.772` | `5.886` |
| Heating demand [kBtu/ft²yr] | `8.23` | `7.45` |
| Cooling demand [kBtu/ft²yr] | `14.87` | `15.11` |
| Source energy [kWh/Person yr] | `3172` | `3165` |
| Errors / warnings | `0` / `7` | `0` / `7` |

METr ignores the exported fan run time (`6,000` minutes a year). It shows its own for each row, `10,000` minutes for a range hood and `11,286` for a dryer, in both builds, so two rows of each type doubled the daily exhaust.

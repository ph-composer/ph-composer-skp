# Photovoltaics in SketchUp 2026 and METr (`PV01` to `PV05`)

On 2026-12-24, Claude ran the five photovoltaic cases for
[#776](https://github.com/ph-composer/ph-composer-skp/issues/776) on SketchUp 26.1.188 (macOS, Ruby 3.2.2) and live
METr v.1.98/2.75. The build was `b6c7f5c39eca` from `main` at `e91445f2`, with honeybee-ph 2.0.3 and PHX 2.1.3. The
Model was the synthetic mixed-use fixture with its Segments renamed Main (residential) and Annex (non-residential).
Raw models, exports and screenshots were not kept.

| Case | Outcome | Summary |
| --- | --- | --- |
| `PV01` | pass | Two Arrays, one moved to Annex in one Undo step, each on one Room and in one METr case |
| `PV02` | pass | New, typed values, Undo, Redo, the Segment deleted, the Export row and Locate |
| `PV03` | pass | Duplicate, Delete, Segment chosen in place, save, close and reopen |
| `PV04` | fail | Every file calculates with 0 errors, but source energy does not drop |
| `PV05` | fail | METr does not apply the off-site factors. The calculator runs, seen only in corrected copies |

## METr gives an exported Array no credit

The same Model, Main under Phius 2024 ZERO, 3,000 kWh/yr:

| PV device | Source energy, kWh/person yr |
| --- | ---: |
| None | 3147 |
| Exported by PH-Composer | 3147 |
| Added in METr with its own controls | 1939 |
| Exported, with `idCPH` 1 added to the device by hand | 1939 |

The drop is 3,000 kWh x 2.014 / 5 occupants. METr read the exported values correctly: its in-memory model held the
production, factor and capacity in the file.

`idCPH` is the only field that mattered. METr writes it on a device it creates, with the value of the PH case's id.
PHX does not write it. Each of these alone left 3147: a device id of its own, every usage flag on, `auxEn` and
`auxEnDHW` 0 in place of `NaN`, `Uf` 1, no `sUtilPVro`, and the device from WUFI-Passive's own METr export of
`Multi_Room_Complete`, which has no `idCPH` either.

Added later the same day: opening the device's form in METr fills in `idCPH`. The same file then gives 1939 where it gave
3147, with nothing edited. METr's form also hides Location, and off-site energy counts on CORE 2024. The
[report for METr's team](../../features/unscheduled/photovoltaics/metr-report/report.md) has all five problems with files
to repeat them.

## What METr does once an Array counts

Measured on copies of the exports with `idCPH` added. They show what a fix has to handle and are not acceptance of the
shipped export.

| Array | Program | Credited | Phius asks for |
| --- | --- | ---: | --- |
| On-site, entered factor 1.0 | 2024 ZERO | 100% | 100% |
| On-site, entered factor 0.75 | 2024 ZERO | 100% | The entered factor |
| On-site, calculator | 2024 CORE, 2024 ZERO, 2021 CORE | 75% | The calculator's result, on CORE residential |
| Off-site, owned | 2024 ZERO, 2024 CORE | 100% | 75% on ZERO, none on CORE |
| Off-site, community | 2024 ZERO | 100% | 75% |
| Off-site, virtual power purchase agreement | 2024 ZERO | 100% | 75% |
| Off-site, renewable energy certificates | 2024 ZERO | 100% | 20% |

- **METr ignores a typed factor.** Its form has none for "User defined". Guidebook 1.4.4.14 has the user multiply the
  production by 0.75 for CORE non-residential.
- **METr does not apply the N-4.2 factors.** Decision PV-D12 sends 100% and expected METr to apply them.
- Writing `idCPH` alone would therefore credit too much for both.

## Method

- `PV01` ran through the bridge. `PV02` and `PV03` used background clicks and typing in the panel and native Edit >
  Undo and Redo. In `PV02` the Segment was deleted from the Zones table, and a second Array was added through the bridge
  before Locate so that "1 of 2" showed the narrowing. In `PV03` the two starting Arrays came from the bridge.
- `PV04` used three exports and `PV05` twenty: no Array, entered and calculator under 2024 and 2021 CORE and ZERO, and
  each off-site kind under 2024 CORE and ZERO. Codex (gpt-6.3-astra) loaded them in METr with cloud sync off.
- The first eight off-site exports held no Array because of an error in the test script. They were exported again
  before METr read them.
- The comparison runs used PHX's `scripts/metr/metr_web.py` and METr's in-memory model.

# Annual Hot Water Heater draft

December 4, 2026. [Issue #627](https://github.com/ph-composer/ph-composer-skp/issues/627).

The installed baseline `d3790f63c369` refused an annual Hot Water Heater with
no ratio as `validation.failed`. The result left the test Model unmodified.

SketchUp 26.1.188 on macOS 26.7.1, Ruby 3.2.2. The candidate loaded build
`952104c7fd4a` from `f4250ddd44ee`. All 889 installed files
matched its RBZ, SHA-256 `acbe4f73700b1c75c18f7bddbedfb46aabe2de0b893f8a419e8494836d047dba`.

| Check | Observation |
| --- | --- |
| Create and save | Created an annual Heater linked to HWS-1 on a disposable copy of the synthetic M06 Model. Its stored values carried the annual variant and System without a performance ratio. |
| Fresh reopen | The Heater ID, linked System, and full catalog row were identical in a different SketchUp process. The single blocking preflight finding, `mechanical.hot_water_heater_incomplete`, located that Heater. |
| Attempt export | The task returned `mechanical.hot_water_heater_incomplete` with effect `none`. The scratch destination received neither an HBJSON nor an Export report. |
| Complete and export | A guarded entry of 2.5 kept the Heater ID and System. Mechanical preflight cleared the finding. A new export completed and the HBJSON carried the same annual Heater identifier and ratio 2.5. The completed record was saved. |

The browser preview exercised the New Heater form, the missing-ratio marker,
and the ratio cell through completion. The focused suite passed on Ruby
2.7.2 and 3.2.2 with 72 tests and 862 assertions each, plus 76 mechanical
panel tests and 20 hot-water Python/PHX tests. Local `make ci` passed.

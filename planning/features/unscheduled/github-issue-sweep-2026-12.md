# GitHub issue sweep, December 2026

DATE: 2026-12-16
STATUS: Paused. The first run stopped on 2026-12-17 and the second on 2026-12-24; what is left is at the end of this file.
AUTHOR: Ed May, BLDGTYP, with Claude
ISSUE: one per row below; the first run's start at [#765](https://github.com/ph-composer/ph-composer-skp/issues/765)

The first 27-Zone, 15-unit multifamily model built in PH-Composer 0.2.0a5 produced 34 issues on
2026-12-15 and 2026-12-16 (#765 to #777, #779 to #799). On 2026-12-16 Ed asked for all of them that
can be done without him to run through `implement-loop` and `pr-loop` from one session.

## Ed's answers (2026-12-16)

- **Upstream:** PRs in PHX and honeybee-ph may be opened, reviewed, merged and published to PyPI, limited to
  this issue list.
- **Group C:** "Build them all", on the conductor's recommended choices, merged, with every decision listed
  below for Ed to veto. This replaces the plan-first default for these nine issues only.
- **Display:** the Mac stays unlocked for this run through `caffeinate -d -i -t 86400`; no setting was changed.
- **SketchUp:** this session has the only seat for the day. App access and full-screen control were approved at
  09:28 EST and are kept until the last host step. Background clicks in the viewport and the panel both land.
- **Installed size (2026-12-17, [#858](https://github.com/ph-composer/ph-composer-skp/issues/858)):** "raising the limit is fine. Approved."
  The ceiling goes from 30,000,000 to 32,000,000 bytes and the baseline resets to 29,999,694, the size on `main` at
  `9a6545b5`; the 2,500,000 growth allowance is unchanged. Keeping one copy of the repeated licence text stays a follow-up.

## Rules for this run

- One conductor session, one background subagent per stage, one branch and one PR per issue. Stages run
  one after the other: nearly every one bumps `shell/api.rb` and regenerates the guide and API reference.
- The conductor compacts in place and continues. This file is the state of record: a row changes in the same
  turn as its PR.
- Claude merges every PR once its threads are answered and CI is green, including the paths `REVIEW.md`
  then listed under "Always require human merge" (Ed, 2026-12-11; #923 removed the list). The final report
  names those PRs.
- Reviewer: `gpt-6.3-astra` through `codex_pr_review.py`, with the script's own fallback chain. Its version
  check exits 2 until Codex 0.178.0 is a day old (2026-12-16, 17:19 EST); the model answered a probe.
- A stage verifies the issue's cause against the code before it changes anything. An issue found wrong or
  already fixed is closed with the evidence.
- Only the conductor drives SketchUp. A stage stops at "ready for host" when its issue has a native gesture;
  rows that cannot be run are recorded under "Host rows owed", not waited on.
- Client files are read only as copies under `_private/`. Issues, PRs, fixtures and this file name no client.
- New defects found on the way become issues. They join the queue only if they block a row in it.
- Every choice made on Ed's behalf goes in "Decisions taken for Ed".

## Group A: Composer only, scope clear from the issue

| Order | Issue | Scope | Priority | State |
| --- | --- | --- | --- | --- |
| A1 | [#777](https://github.com/ph-composer/ph-composer-skp/issues/777) | Opening on its Face's edge stops the export; preflight says ready | P1 | Merged 2026-12-16 on Ed's word, [PR #800](https://github.com/ph-composer/ph-composer-skp/pull/800): an opening on its Face's edge exports. The host check passed at d559e4ce |
| A2 | [#769](https://github.com/ph-composer/ph-composer-skp/issues/769) | Heating coverage above 100%; METr will not calculate | P1 (was P2) | Merged 2026-12-16, [PR #801](https://github.com/ph-composer/ph-composer-skp/pull/801): the blended heat pump takes what the electric heaters leave, or the share entered in the Segment's settings; a preflight warning where the total is not 100% |
| A3 | [#790](https://github.com/ph-composer/ph-composer-skp/issues/790) | Space created at the model root is written and never listed | P1 | Merged 2026-12-16, [PR #803](https://github.com/ph-composer/ph-composer-skp/pull/803): Create Space outside the building places the Space in the active Building Version, as Make Zone does; a Space already left outside gets a finding and an action that moves it in. A panel button for that action is [#804](https://github.com/ph-composer/ph-composer-skp/issues/804), P3, on the Spaces view |
| A4 | [#779](https://github.com/ph-composer/ph-composer-skp/issues/779) | Number of floors on a Building Segment | P1 (was P2) | Merged 2026-12-16, [PR #805](https://github.com/ph-composer/ph-composer-skp/pull/805): a **Number of floors** under Phius certification in the Segment's settings, exported to HBJSON, METr and WUFI-Passive and listed in the Export report; a preflight warning where it is blank and the Zones are on several Levels. honeybee-ph's description of the field is corrected (1.33.86); PHX's still says above-grade stories |
| A5 | [#795](https://github.com/ph-composer/ph-composer-skp/issues/795) | One floor area for per-area ventilation | P1 (was P2) | Merged 2026-12-16, [PR #808](https://github.com/ph-composer/ph-composer-skp/pull/808): the Programs view works people and ventilation per floor area over the Zone's Floor Faces, the area honeybee and PHX use; the column, its tooltips and the Export report state it, and a preflight warning names a Zone whose Spaces have more floor |
| A5b | [#806](https://github.com/ph-composer/ph-composer-skp/issues/806) | Air changes per hour: net volume on screen, gross volume in the export | P1 | [PR #818](https://github.com/ph-composer/ph-composer-skp/pull/818): the Programs view works air changes over the Zone's gross volume, the one honeybee and PHX use; a **Gross volume** column, the Ventilation tooltip and the Export report state it, and a preflight warning names a Zone whose Faces do not close as one solid. The report lists the volume read back from the HBJSON and names a Zone where it differs. No exported airflow changes. Ed, 2026-12-16: one-line fix approved (a solid thinner than 1 cm has no volume) |
| A5c | [#807](https://github.com/ph-composer/ph-composer-skp/issues/807) | Lighting W per floor area: the panel, METr and HBJSON use three areas | P2 | [PR #833](https://github.com/ph-composer/ph-composer-skp/pull/833): the Programs view works a Program's lighting density over the Zone's iCFA, the area Phius applies it to (2024 Guidebook, 1.4.4.9) and METr works it over; it used the Spaces' unweighted floor. The tooltip, the Export report and the guides say that EnergyPlus multiplies the Floor Faces. No exported value changes. WUFI-Passive gives every lighting row a fraction of 1: [PHX#241](https://github.com/PH-Tools/PHX/issues/241) |
| A6 | [#770](https://github.com/ph-composer/ph-composer-skp/issues/770) | Dehumidification on the blended heat pump | P2 | [PR #823](https://github.com/ph-composer/ph-composer-skp/pull/823): **Dehumidification** and its COP under **Heat pump** in the Segment's settings, in the panel and through Agent Access, on at Phius's 1.2 where the heat pump cools, exported to METr and WUFI-Passive, shown in the Blended result and listed in the Export report. Found on the way: [PHX#235](https://github.com/PH-Tools/PHX/issues/235), PHX turns it on where it splits 200 kW of cooling for WUFI-Passive |
| A7 | [#787](https://github.com/ph-composer/ph-composer-skp/issues/787) | Solve cuts Faces that are not convex | P1 | Merged 2026-12-16, [PR #810](https://github.com/ph-composer/ph-composer-skp/pull/810): Solve cuts concave Faces and Faces with holes, one pair per separate region; a subdivided edge no longer stops it with "0 Faces matching"; a failed cut names the Zones and Faces. The first host test found that regions which touch broke the cut and that a later cut made pairs `stale`; both are fixed by drawing each cut line once and by stamping a Face by its corners. The second host test passed |
| A8 | [#788](https://github.com/ph-composer/ph-composer-skp/issues/788) | Solve warns only about real contacts | P2 | Merged 2026-12-16, [PR #821](https://github.com/ph-composer/ph-composer-skp/pull/821): #787 fixed the cause, a finding for every two coplanar Faces where one is not convex, whether they meet or not. This adds the test the issue asks for: 27 Zones on three storeys, 42 pairs, no findings, where the code before #787 gives 210. The point tolerance follow-up is [#822](https://github.com/ph-composer/ph-composer-skp/issues/822), P4 |
| A9 | [#789](https://github.com/ph-composer/ph-composer-skp/issues/789) | Scans skip Groups with no PH-Composer records | P2 | [PR #826](https://github.com/ph-composer/ph-composer-skp/pull/826): reads pass by a Group that holds no record, and Make Zone's rollback check counts what is in one instead of reading it. Offline, 100,000 edges added 35 ms to an edit and 502 ms to Make Zone, and now add nothing measurable. Not merged: the host rows below come first |
| A10 | [#783](https://github.com/ph-composer/ph-composer-skp/issues/783) | Hot water fixture flow | P2 | [PR #815](https://github.com/ph-composer/ph-composer-skp/pull/815): **Fixtures** on a Hot Water System, Standard flow, Low flow or User defined with its number, in the panel and through Agent Access, exported to METr and WUFI-Passive; the Export report lists each Segment's and says when it is the default |
| A11 | [#784](https://github.com/ph-composer/ph-composer-skp/issues/784) | Project and team details | P2 | [PR #828](https://github.com/ph-composer/ph-composer-skp/pull/828): a **Project details** card on the Climate tab: the building's name and address, and the client, owner and designer with their contact details, in the panel and through Agent Access, exported to HBJSON, METr and WUFI-Passive. Only the query named for them answers the values; the Export report names the fields written. [PR #834](https://github.com/ph-composer/ph-composer-skp/pull/834): the project name, year of construction, Owner = Client and the designer's license number join the card and reach METr's `pN`, `bYCon`, `oIsC` and `rLic` (and WUFI-Passive's year, Owner = Client and license number), on honeybee-ph 1.33.88 ([honeybee_ph#170](https://github.com/PH-Tools/honeybee_ph/pull/170)) and PHX 1.61.25 ([PHX#243](https://github.com/PH-Tools/PHX/pull/243)) |
| A12 | [#765](https://github.com/ph-composer/ph-composer-skp/issues/765) | Average occupants, non-residential Segment | P2 | Superseded by deriving from occupancy Programs: [PHX#247](https://github.com/PH-Tools/PHX/pull/247) (1.61.27) derives a non-residential Segment's 24-hour `nOcc` / `OccupantQuantityUserDef` directly from its Rooms' Honeybee `People` load and schedule (keeping design occupancy on `lPersZ`), [honeybee_ph#174](https://github.com/PH-Tools/honeybee_ph/pull/174) (1.33.90) reverts `BldgSegment.average_occupants` (added in #172), and this branch removes the manual UI/preflight/export fields added in [PR #836](https://github.com/ph-composer/ph-composer-skp/pull/836) |
| A13 | [#793](https://github.com/ph-composer/ph-composer-skp/issues/793) | Place many Windows in one step; move a placed one | P2 | [PR #830](https://github.com/ph-composer/ph-composer-skp/pull/830): `units.place` takes a list of up to 100 placements and the new `units.move` up to 100 moves, each all or none in one Undo step, a refusal naming every refused row; a moved Window keeps its instance, id, name, Type and metadata. 100 placements offline: 2.40 s as 100 calls, 0.20 s as one. Waits for a SketchUp check. Editing sill and offset in the Schedule is [#829](https://github.com/ph-composer/ph-composer-skp/issues/829), P3 |
| A14 | [#775](https://github.com/ph-composer/ph-composer-skp/issues/775) | Pipe runs named after their Piping group | P3 | [PR #813](https://github.com/ph-composer/ph-composer-skp/pull/813): a run is named after its Piping group, its role and a number, as "Unit A Trunk 1", in the Schedule, the findings, HBJSON, METr and WUFI-Passive; identifiers are unchanged. A typed name for a twig's tap is [#812](https://github.com/ph-composer/ph-composer-skp/issues/812), P3 |
| A15 | [#799](https://github.com/ph-composer/ph-composer-skp/issues/799) | Small fixes, except the `stale` pairs if they do not reproduce | P3 | Merged 2026-12-16, [PR #825](https://github.com/ph-composer/ph-composer-skp/pull/825): an Assembly can be **Interior**, with an indoor film on both sides; `space.offset_from_zone` allows a wall's thickness; **Add Folder** asks for the dataset name first. #787 fixed the `stale` pairs. Split out: SketchUp's own location and True North ([#824](https://github.com/ph-composer/ph-composer-skp/issues/824), P3, implemented in [PR #890](https://github.com/ph-composer/ph-composer-skp/pull/890), SketchUp 26.1.188 + Codex CU verified, [evidence](../../native-acceptance/evidence/issue-824-sketchup-site-sync.md)) and device names, which PHX drops ([PHX#234](https://github.com/PH-Tools/PHX/issues/234)) |
| A16 | [#794](https://github.com/ph-composer/ph-composer-skp/issues/794) | Zone or Space floor from an outline through the API | P3 | Merged 2026-12-18, [PR #901](https://github.com/ph-composer/ph-composer-skp/pull/901) (`d88c077`, API 1.177): `ph_composer.zones.draw` and `ph_composer.spaces.draw` draw 1 to 100 Zone prisms or Space floors from 2D outlines (3 to 256 points) in one Undo step, all or none; offline timing `zones.draw(27): 0.019s`, `spaces.draw(30): 0.038s`; native SketchUp bridge checks owed below |

## Group B: needs a change in honeybee-ph or PHX first

A merge to `main` in either repository publishes a release to PyPI; Ed gave the go on 2026-12-16. Each fix goes
upstream, is released, and then the pins move here. [PR #809](https://github.com/ph-composer/ph-composer-skp/pull/809)
moved them from PHX 1.61.9 and honeybee-ph 1.33.77 to 1.61.22 and 1.33.86, which hold every upstream fix below.

| Order | Issue | Upstream part | Priority | State |
| --- | --- | --- | --- | --- |
| B1 | [#774](https://github.com/ph-composer/ph-composer-skp/issues/774) | PHX: distribution follows the trunks | P1 (was P2) | [PR #809](https://github.com/ph-composer/ph-composer-skp/pull/809): the pins moved, and the distribution's value follows the trunks in METr and WUFI-Passive. Upstream [PHX#227](https://github.com/PH-Tools/PHX/pull/227), 1.61.16 |
| B2 | [#771](https://github.com/ph-composer/ph-composer-skp/issues/771) | honeybee-ph field, PHX writers | P2 | Upstream merged: [honeybee_ph#159](https://github.com/PH-Tools/honeybee_ph/pull/159) (1.33.81) and [PHX#228](https://github.com/PH-Tools/PHX/pull/228) (1.61.17); pins moved. Here, [PR #819](https://github.com/ph-composer/ph-composer-skp/pull/819): **Summer bypass** on a Ventilator, in the panel and through Agent Access, exported to METr and WUFI-Passive and listed in the Export report; the Building Segment's mode now reads **Summer heat recovery** |
| B3 | [#773](https://github.com/ph-composer/ph-composer-skp/issues/773) | Both program lists; METr's saved value must be read first | P2 | Upstream merged: [honeybee_ph#160](https://github.com/PH-Tools/honeybee_ph/pull/160) (1.33.82) and [PHX#229](https://github.com/PH-Tools/PHX/pull/229) (1.61.18); pins moved. Here, [PR #811](https://github.com/ph-composer/ph-composer-skp/pull/811): Phius 2024 CORE and ZERO in the certification settings, in the panel and through Agent Access, exported to METr as 9 and 10 and named in the Export report. Each program's facts are in `features/certification/program.rb`, for B6 to read |
| B4 | [#772](https://github.com/ph-composer/ph-composer-skp/issues/772) | Heater type that carries a UEF, if none exists | P2 | Upstream merged: [honeybee_ph#162](https://github.com/PH-Tools/honeybee_ph/pull/162) (1.33.83) and [PHX#231](https://github.com/PH-Tools/PHX/pull/231) (1.61.20), a user-defined heater with its own performance ratio and fuel factors; pins moved. Here, [PR #820](https://github.com/ph-composer/ph-composer-skp/pull/820): an electric Hot Water Heater takes an EF or a UEF, in the panel and through Agent Access, and exports as user defined with its performance ratio and its Building Segment's electricity factors; the Export report lists them |
| B5 | [#674](https://github.com/ph-composer/ph-composer-skp/issues/674) | PHX: station name in METr (older issue, same file) | P3 | [PR #809](https://github.com/ph-composer/ph-composer-skp/pull/809): METr gets the climate's name for every Building Segment, and a climate the export does not write has none. Upstream [PHX#230](https://github.com/PH-Tools/PHX/pull/230), 1.61.19. Open until the name is seen in METr |
| B6 | [#802](https://github.com/ph-composer/ph-composer-skp/issues/802) | None: honeybee-ph holds the factors on the Building Segment, not the Site, and PHX reads them there | P1 | [PR #814](https://github.com/ph-composer/ph-composer-skp/pull/814): each Segment exports its program's source energy and CO2e factors, 2.014 for grid electricity under Phius 2024 and 1.832 under Phius 2021 in place of PHX's 1.8. They can be entered with a source, in the settings and by an agent, are listed in the Export report, and an entered one that is not the program's gets a warning. Found on the way: [honeybee_ph#166](https://github.com/PH-Tools/honeybee_ph/issues/166), four numbers in honeybee-ph's own factor sets |

## Group C: new features with design choices

The issue states the need, not the screen or the contract. Each row gets a short PRD with its decisions, then
is built in stages. No Phius workbook, calculator table or other licensed content enters a repository: #781
ships the published formulas and typed limits, and takes location values from the user's own files.

| Order | Issue | What has to be decided | Priority | State |
| --- | --- | --- | --- | --- |
| C1 | [#782](https://github.com/ph-composer/ph-composer-skp/issues/782) | Foundation interface: on the Segment or the Zone; which values are suggested | P1 | Done and archived 2026-12-19: [foundation-interface](../../archive/foundation-interface/README.md). Upstream FI-U1 merged: [PHX#233](https://github.com/PH-Tools/PHX/pull/233) (1.61.22). FI-01, [PR #832](https://github.com/ph-composer/ph-composer-skp/pull/832); FI-02, [PR #835](https://github.com/ph-composer/ph-composer-skp/pull/835); FI-02b, [PR #837](https://github.com/ph-composer/ph-composer-skp/pull/837); FI-03, [PR #839](https://github.com/ph-composer/ph-composer-skp/pull/839); `PHX 1.61.29` vendored (`PH-Tools/PHX#250`, `d94fce2a8a68`). Host rows `FI01` to `FI05` passed on SketchUp 26.1.188 and live METr v1.98/2.75 ([evidence](../../native-acceptance/evidence/foundation-interface-2026-12-19.md)) |
| C2 | [#781](https://github.com/ph-composer/ph-composer-skp/issues/781) | Phius limits: typed limits first; whether the location table can ship in a public repository | P1 | [PR #841](https://github.com/ph-composer/ph-composer-skp/pull/841): each Building Segment's **Performance limits** under Phius certification, typed with a source note each (heating and cooling demand and load, and source energy per person or per floor area), exported to METr's `cliLoc` `aHDem`, `aCDem`, `pHLoad` and `pCLoad` with `selSpCtD` 2, or left to METr with `selSpCtD` 1; warnings for blank limits and for METr's calculation; an Export report table. No location table (licensed). METr's calculation lacks degree days and an electricity price: [PHX#245](https://github.com/PH-Tools/PHX/issues/245). Upstream merged earlier: [honeybee_ph#163](https://github.com/PH-Tools/honeybee_ph/pull/163) (1.33.84) and [PHX#232](https://github.com/PH-Tools/PHX/pull/232) (1.61.21) |
| C3 | [#786](https://github.com/ph-composer/ph-composer-skp/issues/786) | Opaque doors and sleeves: a Window element or a new hosted type | P1 | Done and archived 2027-01-01: [opaque-wall-elements](../../archive/opaque-wall-elements/README.md). Upstream OE-U1 merged (`honeybee_ph 1.33.85`) and OE-U2 merged (`PHX 2.1.0`). OE-01 to OE-03 merged ([#973](https://github.com/ph-composer/ph-composer-skp/pull/973), [#975](https://github.com/ph-composer/ph-composer-skp/pull/975), [#982](https://github.com/ph-composer/ph-composer-skp/pull/982)); #1122 fixed in [PR #1123](https://github.com/ph-composer/ph-composer-skp/pull/1123). Host rows `OE01` to `OE05` passed on SketchUp 27.0.300 and live METr v.1.98/2.75 ([evidence](../../native-acceptance/evidence/opaque-wall-elements-2027-01-01.md)) |
| C4 | [#785](https://github.com/ph-composer/ph-composer-skp/issues/785) | Multifamily lighting and plug loads: inputs, common-area types, export form | P1 | Done, feature complete; host rows MF01 to MF06 owed. MF-01 [PR #838](https://github.com/ph-composer/ph-composer-skp/pull/838): the Segment's multifamily settings and each Space's common-area type, written through Zones' Save and a new Spaces participant; the five loads worked out from N-7 and ENERGY STAR with every missing reason; `multifamily_loads.get` with the values to type into the Phius workbook, and `common_areas.list`. The export claims both extensions and is unchanged. The private test matches the v24.0.2 workbook's saved sample. MF-02 [PR #840](https://github.com/ph-composer/ph-composer-skp/pull/840): a Segment on the Multifamily method exports its loads once on its first Zone as METr user-defined devices (types 17 and 18) in place of the four Phius single-family devices, each Room a plain plug load for EnergyPlus; six preflight warnings, conformance and a report table; nothing upstream. MF-03 [PR #842](https://github.com/ph-composer/ph-composer-skp/pull/842): the Lighting and plug loads section of the Segment settings (method, fixtures, garage, elevators, areas, other loads, five results to type over with their parts, Copy for the workbook) and the Zones / Common areas view with its selection bar; `common_areas.list` gains placeholders and sums and is a snapshot section; two unit quantities; "Multifamily lighting and plug loads" in the user guide. ([multifamily-loads](multifamily-loads/README.md)) |
| C5 | [#776](https://github.com/ph-composer/ph-composer-skp/issues/776) | PV: on the Segment or a Zone; where capacity goes | P2 | Built, on hold for METr's developers (PV04 and PV05 failed 2026-12-24): [photovoltaics](photovoltaics/README.md). Upstream PV-U1 [honeybee_ph#165](https://github.com/PH-Tools/honeybee_ph/pull/165) (1.33.86) and PV-U2 [PHX#236](https://github.com/PH-Tools/PHX/pull/236) (1.61.23) merged. PV-01 [PR #843](https://github.com/ph-composer/ph-composer-skp/pull/843): the Array record, its Building Segment, export to HBJSON and METr, and its checks; merged; host row PV01 owed. PV-02 [PR #844](https://github.com/ph-composer/ph-composer-skp/pull/844): the Mechanical › Photovoltaics › Arrays table, Locate and the user guide; merged; host rows PV02 to PV04 owed. PV-03 [PR #846](https://github.com/ph-composer/ph-composer-skp/pull/846): location (on-site, off-site), on-site method (entered factor, METr's PV utilization calculator) and off-site kind through record, table, export, METr and WUFI-Passive, and the CORE and ZERO program checks; host row PV05 owed. Done, host rows PV01 to PV05 owed |
| C6 | [#792](https://github.com/ph-composer/ph-composer-skp/issues/792) | Split walls at grade: plane or surface, areaway exemption (feeds C1) | P2 | Done, feature complete; host rows GS00, GS01's Undo label and GS04 to GS07 owed: [grade-split](grade-split/README.md), four stages, all merged. Follow-up [#856](https://github.com/ph-composer/ph-composer-skp/issues/856), [PR #859](https://github.com/ph-composer/ph-composer-skp/pull/859): **Select Ground walls** after a split sends the grade and Zones alone, so a wall left out after it was cut no longer refuses it; `grade.select_ground` counts the walls the selection took and answers `not_selected` (API 1.169), and the notice says how many were not selected, or that there are none; host row owed. Follow-up [#860](https://github.com/ph-composer/ph-composer-skp/issues/860), [PR #887](https://github.com/ph-composer/ph-composer-skp/pull/887) (`Merged to main`, `bc84c633`): `grade.select_ground` counts unresolved Ground walls apart in `unresolved` (API 1.174) and the notice names the cause instead of blaming the open Group; verified on SketchUp 26.1.188 (bridge + Codex Computer Use) with a real `add_face` inner-rectangle duplicate (`Selected 7 of 9 Ground walls. 2 could not be resolved (duplicate Face or Zone id).`), and out-of-context `Selection#add` behavior filed as [#888](https://github.com/ph-composer/ph-composer-skp/issues/888) and fixed in [PR #889](https://github.com/ph-composer/ph-composer-skp/pull/889) (`Merged to main`, `4974651c`): `Faces::Locate.in_active_context` filters `Faces::Locate.select` and `grade.select_ground`'s `selected` count to the active edit context (verified on SketchUp 26.1.188 via bridge + Codex Computer Use; `Selection#add` confirmed to add both out-of-context `Face` and sibling `Group` entities). The Undo gap #856 named is [#857](https://github.com/ph-composer/ph-composer-skp/issues/857), [PR #886](https://github.com/ph-composer/ph-composer-skp/pull/886): when the revision changes under the open dialog, it reads `grade.get` again and updates `expected_grade` without replacing user inputs, holding **Split walls** until the read answers and retrying a refused read on edit. GS-01, [PR #845](https://github.com/ph-composer/ph-composer-skp/pull/845): `ph_composer.zones.grade.plan` reads, for a height or a selected surface, which Outdoors and Ground walls would be cut, made wholly Ground or Outdoors, or left whole and why; `grade.get` the saved grade; the Face value `grade` and the setting `ph_composer.zones_grade`. 0.57 s offline on 200 Zones with a 5,000-triangle terrain. Host row GS00 owed. GS-02, [PR #848](https://github.com/ph-composer/ph-composer-skp/pull/848): `ph_composer.zones.grade.split` cuts every wall the plan changes in one Undo step, Ground below and Outdoors above, the Face id on the piece left on the original Face and a fresh id on each other, each Window glued to its piece above, the exemptions and the grade saved; a Face paired by Solve loses `grade`. Host rows GS01 to GS03 passed on 2026-12-16 (the Edit menu's Undo label still to read), GS04 owed. GS-03, [PR #850](https://github.com/ph-composer/ph-composer-skp/pull/850): running it again joins the pieces of each earlier cut and cuts them at the new grade, the piece above keeping the old piece above's Face id, Assembly and data and the same below; a wall the grade leaves is one Face again; a record on the old line leaves the pieces as they are (`grade.line_assigned`); the same grade changes nothing. Host row GS05 owed. GS-04, [PR #852](https://github.com/ph-composer/ph-composer-skp/pull/852): the **Split walls at grade** dialog from the Zones header, on a height or a selected surface, with the summary, the walls left whole and left out, the grade line drawn in the viewport while it is open, and **Select Ground walls** after the split; Floors below grade read inside too; "Split walls at grade" in the user guide. Host rows GS06 and GS07 owed |
| C7 | [#791](https://github.com/ph-composer/ph-composer-skp/issues/791) | Repeat PH-Navigator imports: how changes are shown and chosen | P2 | Planned: [ph-navigator-reimport](ph-navigator-reimport/README.md), six stages; RI-01 to RI-04 can merge without SketchUp. RI-01, [PR #847](https://github.com/ph-composer/ph-composer-skp/pull/847): the Windows export preflight warns `window_type.install_depth_zero` once, without blocking, counting the exported Window Types whose install depth in use is 0; merged. RI-02, [PR #849](https://github.com/ph-composer/ph-composer-skp/pull/849): `assemblies` and `window_types` library kinds, each bringing its products as dependencies, with local part ids worked out from the library's and replacement through the owners' operations so placed Windows follow; merged. RI-03, [PR #851](https://github.com/ph-composer/ph-composer-skp/pull/851): a saved PH-Navigator project reads as a library file through a new file format registration, with `providers.replace_file` for a newer download of the same project; merged. RI-04, [PR #853](https://github.com/ph-composer/ph-composer-skp/pull/853): `ph_composer.library.compare` gives each row its state, differences, uses and choices, and `ph_composer.library.import` imports the chosen rows in one Undo step, all or nothing. [#855](https://github.com/ph-composer/ph-composer-skp/issues/855), [PR #861](https://github.com/ph-composer/ph-composer-skp/pull/861): an import's work grows with its row count, owners checking names through `Records::Engine#named` (300 Materials replaced in 0.31 s, was 7.1 s; 300 hosted rows commit inside the use window) |
| C8 | [#796](https://github.com/ph-composer/ph-composer-skp/issues/796) | Window comfort and condensation checks | P3 | Not started |
| C9 | [#798](https://github.com/ph-composer/ph-composer-skp/issues/798) | CAD underlay import and placement | P3 | [Implemented](../../archive/cad-underlays/README.md), CU02 tracked in [#912](https://github.com/ph-composer/ph-composer-skp/issues/912) |

## Group D: waits on an answer from outside

| Issue | Waits on | What can be done now |
| --- | --- | --- |
| [#766](https://github.com/ph-composer/ph-composer-skp/issues/766) | None (closed 2026-12-20) | Done and verified 2026-12-20: merged in [PR #924](https://github.com/ph-composer/ph-composer-skp/pull/924) (API 1.182; `honeybee-ph 1.33.92` via [honeybee_ph#176](https://github.com/PH-Tools/honeybee_ph/pull/176), `PHX 1.61.30` via [PHX#251](https://github.com/PH-Tools/PHX/pull/251)). SketchUp 26.1.188 and live METr v1.98/2.75 passed ([evidence](../../native-acceptance/evidence/issue-766-shared-segment-exposure-2026-12-20.md)). Upstream follow-ups: [honeybee_ph#177](https://github.com/PH-Tools/honeybee_ph/issues/177), [PHX#252](https://github.com/PH-Tools/PHX/issues/252), [PHX#253](https://github.com/PH-Tools/PHX/issues/253) |
| [#767](https://github.com/ph-composer/ph-composer-skp/issues/767) | None (closed 2026-12-20) | Done and verified 2026-12-20: merged in [PR #930](https://github.com/ph-composer/ph-composer-skp/pull/930) (API 1.183; `PHX 1.61.31` via [PHX#254](https://github.com/PH-Tools/PHX/pull/254)), derived in `PHX/from_HBJSON` (no `honeybee_ph` change, no duplicate `orphaned_shades`), adding `segment_shading` + `SegmentShadingReport`. SketchUp 26.1.188 and live METr v.1.98/2.75 passed ([evidence](../../native-acceptance/evidence/issue-767-inter-segment-shading-2026-12-20.md)). Upstream follow-up: [PHX#255](https://github.com/PH-Tools/PHX/issues/255) |
| [#768](https://github.com/ph-composer/ph-composer-skp/issues/768) | None (closed 2026-12-20) | Done and verified 2026-12-20: Stage `768-01` merged in [PR #932](https://github.com/ph-composer/ph-composer-skp/pull/932); `MU01` passed on SketchUp 26.1.188, live METr v.1.98/2.75, and Windows `WUFI-Passive V.3.6.0.1` Load A/B in Parallels ([evidence](../../native-acceptance/evidence/issue-768-mixed-use-2026-12-20.md), docs in [PR #933](https://github.com/ph-composer/ph-composer-skp/pull/933)) |
| [#797](https://github.com/ph-composer/ph-composer-skp/issues/797) | Phius, on the METr input for the seasonal method | The permanent or deciduous marker and the export choice |
| [#780](https://github.com/ph-composer/ph-composer-skp/issues/780) | Its own checklist | Tracking issue; ticked as rows merge |

## Decisions taken for Ed

| Issue | Decision | Why |
| --- | --- | --- |
| #774 | PHX sets the distribution's demand recirculation when it reads the HBJSON, not in the writers | The WUFI importer drops the trunk flags ([PH-Tools/PHX#226](https://github.com/PH-Tools/PHX/issues/226)), so deriving the value in a writer would overwrite one read from a WUFI file |
| #774 | The class default stays on | It is public API; only models read from HBJSON change |
| #771 | A ventilator without the new value exports as having a bypass, as before | Old files must not change |
| #771 | Units merged into one device have a bypass only if every unit does | The export must not claim a bypass some units lack |
| #771 | A new Ventilator has no value, like an existing one: the table reads Yes (default), the Export report Yes (not entered), and it exports as having a bypass | A value written for the user would read as one somebody checked (as #783) |
| #771 | No finding for a Ventilator with no value | It would add a row to every existing Model, and the table and the Export report already say it. The user guide and the agent guide say to set No for a unit without one |
| #771 | The Building Segment's **Summer bypass** is now **Summer heat recovery**, its options Always, Temperature-controlled bypass, Enthalpy-controlled bypass and None | Under the old label Always read as always bypassing and means the opposite. The options read as they do in the 2024 Guidebook, 1.4.4.10 |
| #771 | Its stored name stays `summer_bypass_mode` | It is the name in honeybee-ph, PHX and the HBJSON. Settings are stored whole, so a new name would make every saved Segment's settings invalid and stop its Model's export until they are entered again |
| #771 | No finding where a Segment's mode and its units' bypass disagree | Not in the issue. The guides say to keep Always where no unit has a bypass |
| #769 | The heat pump's share is its own Segment extension, shown as a **Heat pump** section under Mechanical in the Segment settings | The heat pump export has to read it, and the Mechanical settings export already reads the heat pump export |
| #769 | A Segment whose heaters cover 100% or more exports its heat pump at 0% heating, with a warning | A new heater starts at 100%, so the heat pump would otherwise lose its heating unseen |
| #769 | A Segment with no heating device gets no warning | Nothing there sets a coverage, and a new model would warn on every Segment |
| #769 | An entered share exports as entered, even where the total is then not 100% | The warning names the number to enter; changing a typed value would hide it |
| #790 | A Space created outside the building joins the active Building Version; it is not refused | Make Zone, Make Piping group and Make Ducting group already do this (BV-17), so one rule covers all four |
| #790 | A Space left outside warns and does not block export | Zones outside the building do not block either (BV-35), and a user may keep one there on purpose |
| #790 | Moving one such Space in is a new action, `spaces.adopt_outside`, which an agent may run | `building_versions.adopt_outside` moves everything at once, is reserved to the user, and has no button until BV-S4 |
| #779 | The number of floors is a field of the Phius certification settings, not a section of its own | Phius asks for it beside the building category and use, which are there |
| #779 | The settings say how many Levels the Segment's Zones are on and never enter the number | A Level is not always a full-height floor |
| #779 | Left blank, it exports as 1 as before; the warning does not block, and a number that differs from the Levels gets none | An entered number is the user's |
| #779 | Settings saved before the field existed stay valid and read blank | Requiring the field would block the export of every existing model with certification settings |
| #795 | The screen moved to the export's area, the Zone's gross Floor Faces; no exported airflow changes | honeybee defines the rate against that area and the column's tooltip already said gross. Phius 2024 sets no rate per floor area: 1.3.4.2 (pp. 34-36) asks for airflow per person and per room, and the local code for non-residential |
| #795 | A Zone of several storeys still exports its rate over its Floor Faces alone, now with a warning | Counting every storey needs a Program per Zone in the export. The warning says to make each storey a Zone or enter the airflows |
| #795 | A Zone with no Spaces shows no ventilation, with the reason, instead of a number | PHX gives such a Zone none |
| #795 | Air changes ([#806](https://github.com/ph-composer/ph-composer-skp/issues/806)) and METr lighting ([#807](https://github.com/ph-composer/ph-composer-skp/issues/807)) are issues of their own | They use another volume and another area, and the fix may change exports. Lighting on screen keeps the Spaces' floor area, which METr matches where no Space is weighted |
| #806 | Ed, 2026-12-16: gross volume. The screen moved to the export's volume, the Zone's gross volume; no exported airflow changes, so the residential default's 0.4 air changes stay on gross volume | honeybee defines the value for the entire zone and works it over `Room.volume`; honeybee-ph and PHX follow. Phius 2024 gives no air change input: 0.3 on net volume is an informative recommendation (I-2.3, p. 191), and the requirement is airflow per person and per exhaust room (1.3.4.2, pp. 34-36). The alternative, not taken: export each Zone's net-volume airflow, which lowers every export on the residential default |
| #806 | A Zone has a gross volume when its Faces form one solid that closes within 1 cm, however they are drawn. Any other shows "?" for its volume and its air changes, with a warning that does not block | PHX reads the HBJSON at 1 cm and turns the Faces outward. An open Zone gets a number that depends on where the building stands. Blocking would stop models that export today |
| #807 | A Program's lighting density works over the Zone's iCFA on screen; the export still writes the density as entered | Phius applies it to each space type's fraction of iCFA (2024 Guidebook, 1.4.4.9), and METr multiplies PHX's `instLP` by the Space's share of iCFA and the zone's iCFA, which a round trip test confirms. A density scaled to make EnergyPlus agree would put a number Phius does not review into METr |
| #807 | No finding for the difference from EnergyPlus | It is the same for every Program with a density; the tooltip, the Export report and the guides say it |
| #773 | WUFI-Passive exports of a Phius 2024 project write the 2021 program of the same level, with a warning | The 2024 Guidebook (Table 1.4.4.1.0) says WUFI-Passive has no 2024 option and to use 2021 |
| #773 | A new Building Segment still starts at Phius 2021 CORE | A Segment with no settings stores nothing, so nothing tells a new one from an old one, and a newer default would change what existing Models export. Starting new ones at 2024 needs a value written when a Segment is made. The contract date decides the program (2024 Guidebook, 0.6), which PH-Composer does not know. The Export report now lists each Segment's program, so a Segment left at the default shows |
| #773 | The Export report, the user guide and the agent guide say that a WUFI-Passive file made from the HBJSON names the 2021 program | PH-Composer has no WUFI-Passive export ([#764](https://github.com/ph-composer/ph-composer-skp/issues/764)), but PHX makes one from the same HBJSON and gives its warning in its own log only |
| #783 | A new System has no fixture choice, and one with none exports as low flow, as before; the panel and the Export report call it the default, not a choice | A value written for the user would read as a choice nobody made, and existing Models must not change |
| #783 | No finding where nothing is chosen | It would add a row to every existing Model. The Export report and the table already say it is the default. Phius wants a fixture schedule behind Low flow (2024 Guidebook, 1.4.4.13, pp. 93-102), which the user guide and the agent guide say |
| #783 | A typed effectiveness is above 0 and up to 1 | honeybee-ph's bound, without a 0 that would mean no hot water. The Guidebook gives no range and no numbers: 1.0 and 0.95 are what WUFI-Passive saves, and what METr expects beside the two fixed choices is not checked |
| #783 | A choice on a System whose method carries none, or that differs from another System of its Segment, is kept, not refused; it is noted where WUFI-Passive and METr get something else, so a choice of Low flow that they get anyway is not; no method is set for the user | Only Piping per unit and Piping per floor carry fixtures, and a method nobody chose could change which one PHX uses for the Segment |
| #772 | The source energy and CO2e factors sit on the heater | METr and WUFI-Passive store them on the user-defined device, not on the Site |
| #772 | The user says what the number is: EF; UEF, tank; or UEF, tankless | Only a tank's UEF is converted to an EF, and whether a Hot Water Tank is in the Model does not tell, because a rated heater should have none |
| #772 | PH-Composer converts a tank's UEF and lets the EF be no more than 0.96, for every Phius edition | The 2024 Guidebook publishes the formula (1.4.4.14, p. 103); its footnote 37 reads "Minimum of 0.96 or calculated energy factor", taken as the lesser. The 2021 Guidebook (v3.2, 6.10.7) has the same formula and no limit, which differs only above a UEF of 0.934. A user who wants that number can enter it as the EF |
| #772 | A rated heater whose System serves Building Segments with different electricity factors blocks the export | honeybee-ph keeps one system per identifier, so one Segment would get the other's factors. One building certifies under one program, so different factors are usually a setting missed in one Segment |
| #772 | A rating is at most 1, and a tank's UEF that converts to an EF of 0 or less is refused | An electric resistance heater cannot be above 1, and a heat pump water heater's UEF typed here would read as one |
| #772 | No finding for a Hot Water Tank on the System of a rated heater | The Tank may be another one. The guides say not to add a Tank for the heater's own, whose losses the EF already counts |
| #674 | In PHX a blank climate name keeps METr's old text, User defined and Not defined, and the name PHPP uses is untouched | PHPP picks its own climate block by that name, so changing it would change PHPP files |
| #674 | A climate the export does not write has no name in the HBJSON, in place of honeybee-ph's default, New York | PHX now passes the name to METr, where New York would read as a real station. The other default values stay honeybee-ph's |
| #674 | The issue stays open until a station name is seen in METr | Its "Done when" asks for what METr shows after import, and no METr file has been loaded since the fix |
| #774 | The pins moved to honeybee-ph 1.33.86 and PHX 1.61.22 on the day they were released | The 24-hour rule covers pnpm packages only. Both are our own, and each wheel matches the hash in `uv.lock` |
| #774 | The METr warning about a Fan's quantity now names kitchen hoods and dryers only | From 1.61.14 PHX writes a user-defined Fan's flow times its quantity to METr and WUFI-Passive, so exports of such Fans with a quantity above 1 change and nothing is lost |
| #775 | The group's name is in the run's name everywhere, not only in the export | The Schedule, the findings and the Export report then name a run as METr does |
| #775 | Numbers restart for each group name and role | "Unit B Trunk 1" reads as that unit's first trunk |
| #775 | Two groups of one name, or two placements of one group, share one count, across Hot Water Systems too | METr lists a case's trunks together, so no two runs may read the same. Names are compared without case or extra spaces |
| #775 | A run in a group with no name stays "Trunk 1" | There is no name to show, and an id would mean nothing to a reviewer |
| #775 | A group never renamed exports under its default name, as "Piping group 1 Trunk 1" | It still tells the groups apart; the user guide says to rename each group after its unit type |
| #775 | A tree across two groups needs no rule | It cannot export: a branch whose trunk is in another group already blocks as unconnected, and each run keeps its own group's name |
| #775 | A long name is not cut | PHX writes the name whole to METr and WUFI-Passive and neither writer has a limit. Whether METr itself shortens one on loading is a host row |
| #775 | A typed name for a twig's tap is its own issue, [#812](https://github.com/ph-composer/ph-composer-skp/issues/812) | As a role value it would make every stored twig invalid and change run identifiers |
| #802 | The Certification Guidebooks' 2.014 and 1.832 for grid electricity, not the rounded 2.0 and 1.8 that other Phius documents and honeybee-ph's factor sets give | Guidebook v25.1.0 1.4.4.2 and v3.2 6.2.3 are where each edition states the factor for certification |
| #802 | Phius 2018 exports 2.8. Phius 2015 keeps 1.8, with a warning to enter a factor | Phius states 2.8 for 2018 (2021 Standard Setting Documentation, 4.3.2.2); no document at hand gives one for 2015 |
| #802 | A Segment with no certification settings exports 1.832, so every existing export changes from 1.8 | It exports as Phius 2021 CORE |
| #802 | A site outside the United States gets the United States factor unless one is entered, and the Canada and Japan factors Phius publishes raise no warning | A Model holds no country, and latitude and longitude do not give one safely |
| #802 | Electricity, natural gas and LPG only; PHX keeps its defaults for the other thirteen fuels | Those are the fuels an Equipment Set's devices can use |
| #802 | An entered factor that is not the program's exports as entered; the warning does not block | The number is the user's |
| #770 | The switch and the COP sit on the Building Segment, beside the heat pump's heating share | The export blends one heat pump per Segment, and METr and WUFI-Passive hold one switch and one COP per system |
| #770 | Dehumidification is on by default, so every existing Model whose heat pumps cool exports it from now on, at a COP of 1.2 | The 2024 Guidebook (1.4.4.13) has it checked for a heat pump, and a Segment with no settings stores nothing that tells a new one from an old one. The API note, the user guide and the Export report say so |
| #770 | A typed COP is above 0 and at most 20; left blank it is 1.2, marked as the Phius default, for every Phius edition | 20 is the most METr takes. The Guidebook gives no range, and the 2021 edition (v3.2, 6.10.3) has the same 1.2 |
| #770 | A heat pump with no cooling ratings exports no dehumidification, whatever is set, and gets no finding | PHX would read it as a device that covers all of the cooling. The Blended result and the Export report say why |
| #770 | Useful dehumidification heat loss is always off, with no setting | An air-source heat pump rejects that heat outdoors |
| #770 | No coverage is divided with another device | Neither format has one, and PH-Composer has no other device that dehumidifies. A stand-alone dehumidifier is not modelled; the user guide says to check the entry in METr |
| #770 | No finding where dehumidification is turned off | Turning it off is the user's choice, and the Export report lists it |
| #788 | PR #821 left overlaps within 0.0254 mm for a separate fix ([#822](https://github.com/ph-composer/ph-composer-skp/issues/822)) | A rule for them was written and withdrawn: three review rounds each found a hole in it. No real model has shown the case |
| #789 | What a Group holds is kept between commits, not worked out on each one | Finding that a Group of 100,000 edges holds no record costs as much as one walk |
| #789 | Make Zone's rollback check only counts what is in a Group that holds no record | It read every edge at the Model root, which was most of Make Zone's time. Make Zone writes nothing in such a Group |
| #789 | Only Make Zone's check changes; other actions at the Model root still read everything there | The issue names Make Zone, and each action has to say what it changes |
| #799 | Interior is honeybee's `Surface` as an Assembly's exterior condition, not a new flag | It is the word the Face has, so the film check from #630 agrees on a Surface pair with no rule of its own |
| #799 | An interior Assembly never sets a Face's boundary | Only Solve makes a Surface, with its pair |
| #799 | A Space may cross its Zone by the thickest Assembly on the Zone's Wall Faces, or 0.5 m where none is known | Which wall it crosses is not known. 0.5 m covers a thick Passive House wall, and a Space drawn beside the building is metres away |
| #799 | A climate folder's dataset name is required, in the panel and through Agent Access, with no suggestion from the folder | The suggestion is what put a folder's name into an export |
| #799 | Writing the location and True North to SketchUp is its own issue, [#824](https://github.com/ph-composer/ph-composer-skp/issues/824) | `ShadowInfo` writes survive `abort_operation`, and what Undo does to them is not measured |
| #784 | Project details are a card on the Climate tab after Site location, with one dialog and one Undo step; their own feature, `ph_composer.project`, adds the card through a new source-card contribution | Site location, the other Model setting with a card and a dialog, is there. Setup holds this computer's settings, and the Export tab names no feature |
| #784 | The fields are what PHX writes to METr and WUFI-Passive: name, street, city and postal code for the building and the owner, and those with telephone and email for the client and the designer | A field that does not reach METr would read as one that does |
| #784 | No project name, year of construction, "Owner = Client" or license number | None has a carrier: PHX writes no `pN` and drops the license number ([PHX#237](https://github.com/PH-Tools/PHX/issues/237)), and honeybee-ph drops the other two ([honeybee_ph#167](https://github.com/PH-Tools/honeybee_ph/issues/167)). The pane and the user guide say to type them in METr |
| #784 | Superseded by PR #834: the four fields are offered. The project name is its own field on honeybee-ph's `ProjectTeam.project_name`, not the Model's `display_name`; Owner = Client is true or null, never false; the year is four digits | `display_name` falls back to the identifier, so PHX could not tell a name from none; an entered false would match honeybee-ph's default in the conformance check, and METr's default is false |
| #784 | A blank name exports nothing, never the SKP's file name; METr then reads Project | A file name such as a job number would leave in a file the user did not name it in |
| #784 | The panel says Designer, with a note that METr and WUFI-Passive call it the responsible person | The issue's word; the responsible person is the designer's role in both |
| #784 | Only `ph_composer.project.details.get` answers the values. An update, a refusal, a finding, the result document and the Export report's text name fields, never what they hold. The report file keeps its embedded copy of the HBJSON, so it holds them as the HBJSON beside it does, and the report and the guides say so | These are people's details; a test reads every query a read-only agent can run without arguments, the log, a support report and the feedback preview. Leaving the HBJSON out of the report would change the report of every export, outside this issue |
| #784 | A blank text, a control character and a text that reads as a file location are refused, at most 200 characters | A file location anywhere in the HBJSON stops every export at the artifact guard; a control character makes a WUFI-Passive XML file unreadable |
| #784 | No finding when nothing is entered; the Export report always has a Project details section | A finding would add a row to every Model. The section says what METr and WUFI-Passive get |
| #793 | `units.place` takes the list; no second placing operation | Pre-release: one operation with one shape. The Place tool sends a list of one |
| #793 | At most 100 rows in `units.place` and in `units.move` | An agent's reply over 24 KiB loses its value and detail. 100 placed references with seven-digit paths, or 100 refusals with the longest message, fit; the 250 of the line gestures do not |
| #793 | One refused row refuses the list, and `detail.refused` lists every refused row by index with its code and message; the outcome's code is the first one's | The caller fixes every row in one round. One row alone keeps its own message, so the Place tool reads as before |
| #793 | Rows of one list that overlap are both refused, each naming the other in `overlaps` | Either may be the one to change |
| #793 | One list may hold Windows on several Faces, Zones and Types | 94 openings sit on many Faces; the Faces are located through one walk of the Zones |
| #793 | A move stays on the Window's own Face, by its own anchor, and keeps its direction; for another Face, remove and place it | Changing Face or Zone is a placement. Offsets read from `host_extent` mean the Face it is glued to |
| #793 | A move leaves out `x_m` or `y_m` to keep it | A sill changes with `y_m` alone |
| #793 | Moves in one list are checked where every Window ends up | Two Windows can swap places in one step |
| #793 | A mirrored, scaled, sheared or locked Window, one whose geometry differs from its Type, and one with no host refuse to move, as `units.return_to_host` refuses | Offsets measured from a mirrored anchor would land it on the wrong side; each has its own repair |
| #793 | A Window lying outside the Face it is glued to, as after a cut, refuses `window.overhang` and says to re-host; one still partly on it may move | SketchUp keeps the glue on the old Face after a cut, so offsets would measure from the wrong Face. Moving a Window back inside a shrunken Face is a repair |
| #793 | No panel control for the list or the move; editing sill and offset in the Schedule is [#829](https://github.com/ph-composer/ph-composer-skp/issues/829) | The Schedule's rows carry no offsets, so it is not a small change to an existing pattern |
| #793 | Not merged before a SketchUp check | Many glued `add_instance` calls in one operation and a glued Window moved within its Face, each with one native Undo, are not rows of `context/SKETCHUP_HOST_BEHAVIOR.md` |
| #765 | Superseded: do not carry a separate Segment `average_occupants` field; derive non-residential `nOcc` / `OccupantQuantityUserDef` in PHX (1.61.27) from each Room's Honeybee `People` program and schedule, keeping each Room's design occupancy on `lPersZ` | Keeping occupancy in two places drifted from the Room's occupancy program (`honeybee_ph#174`, `PHX#247`) |
| #781 | No Phius location table and no calculated limit in PH-Composer: the user types the limits from Phius's calculator | The calculator's location values (degree days, electricity price) are licensed and are not in the station files. Decision: no location table, because licensed |
| #781 | A Segment with no limits entered keeps exporting honeybee-ph's 15/15/10/10 under "User defined", with a warning | Old Models must not change what they export, and "Calculate from climate data" is unproven |
| #781 | **Calculated by METr from climate data** is offered, warns at every export and greys out the four typed limits, which stay in the Model | Ed's brief asks for it. PHX writes the climate data without degree days or an electricity price ([PHX#245](https://github.com/PH-Tools/PHX/issues/245)), so the result needs checking |
| #781 | The source energy limit is stored per person (residential) or per floor area (non-residential), each with its own note, and goes to the export report only | Phius's unit follows the category (2024 Guidebook 0.5.4); neither METr nor WUFI-Passive nor honeybee-ph has a field for it |
| #781 | Limits are stored in SI and shown in the user's units; honeybee-ph's `PHIUS2021_*` names are left as they are | The pinned honeybee-ph already documents them in kWh/m² a year and W/m², and PHX writes them to METr unconverted |
| #792 | GS-01's changes to the plan, GS-D18 to GS-D27 in [the packet](grade-split/DECISIONS.md): a glued component found by its box on the wall, not by glue alone; a piece's width is its extent along the wall or its thickness, not its shortest edge; the lock, glue and touching-Zone checks only for walls the split would change; the plan reads in a Locked version; a reason carries its message; 50 Floors below grade listed with a total; no prefilter, at 0.57 s offline | Each keeps the plan's intent where its wording would have dropped a large piece, reported walls that need no fix, or refused a read |
| #792 | GS-02's changes to the plan, GS-D28 to GS-D37 in [the packet](grade-split/DECISIONS.md): `FaceSplit` only gains `allow_glued:` (it already cuts by lines); extension data that cannot be copied, and a component glued to a cut wall but on no piece above, leave that wall whole; a run that changes no wall writes nothing, the grade included; GS-02 merges with host rows GS01 to GS04 owed; the stub splits a planted Edge where a line ends on it; GS-01's box overlap no longer raises on a flat component seen edge on. 3.6 s offline for 800 cuts over 200 Zones | Each keeps one wall from stopping the run, or keeps the plan's intent where its wording predates #787 |
| #792 | GS-03's changes to the plan, GS-D38 to GS-D45 in [the packet](grade-split/DECISIONS.md): the pieces stand when the joined cut traces them, so the same grade writes nothing; a joined wall is one row with `joins`; an old id a record names, or may name, leaves the pieces as they are rather than refusing the run; joining needs each Edge of the old line to bound only its two pieces; GS-03 merges with host row GS05 owed, the merge of Faces on erasing the line being unmeasured; the walkthrough counts Edges for `manifold` | Each keeps one wall from stopping the run and keeps "run it again" from writing when nothing moved |
| #792 | GS-04's changes to the plan, GS-D46 to GS-D53 in [the packet](grade-split/DECISIONS.md): the grade line has its own overlay and survives a selection change; it follows the pieces' shared edges; new reads `grade.selection` and `surface_label`, and the plan's `results` filter and `changes` count; **Select Ground walls** is a view command over every Ground wall; Floors below grade sampled inside; GS-04 merges with host rows GS06 and GS07 owed | Each keeps to the PRD's screen with operations that exist, and keeps the line in view while the user selects walls |
| #856 | `grade.select_ground` counts from SketchUp's selection after the add and answers `not_selected`, and the notice blames the Group open for editing | SketchUp selects nothing outside the open context and says nothing (`context/SKETCHUP_HOST_BEHAVIOR.md`); counting the walls asked for reported 8 selected where 4 were. Whether Faces in closed Zone Groups are selected from the Model root is GS06's question |
| #856 | Every Ground wall selected says nothing; a refusal is left to the panel's own warning | The panel says nothing for a view command that worked and already warns on a refused one |
| #856 | The Undo gap the issue also named is its own issue, [#857](https://github.com/ph-composer/ph-composer-skp/issues/857) | `Closes #856` would otherwise close it unfixed |
| #856 | The comments, the API change note and the guide line were cut down to pass `make rbz`; the installed-size ceiling is [#858](https://github.com/ph-composer/ph-composer-skp/issues/858) | `main` installs about 2 KB under 30,000,000 bytes, and the first gate stopped at 30,000,468 |
| #860 | `grade.select_ground` counts unresolved Ground walls in `unresolved` (API 1.174) apart from `not_selected`, instead of refusing the whole selection | Keeps healthy Ground walls selected, consistent with `faces.select`, while giving the dialog the right cause to name |
| #794 | Separate actions `ph_composer.zones.draw` and `ph_composer.spaces.draw` (API 1.177), batch limit 100 matching `units.place`, no panel control | Keeps `zones.make` and `spaces.create` schemas focused; 100 created or refused rows fit `Pages::REPLY_BYTES` when `affected` lists one row per Zone or Space |
| #794 | Outlines are simple 2D polygons in metres (convex or concave, CW or CCW, optional closing point, no holes), built via explicit `Entities#add_face` with world-normal orientation | Avoids `Face#pushpull` (which crashes SketchUp in a second Model, `SKETCHUP_HOST_BEHAVIOR.md`) and avoids SketchUp's `Z == 0` downward normal on basement roofs |
| #794 | `spaces.draw` defaults `base_height_m` from the hosting Zone's `Floor` Faces (falling back to lowest envelope Face if unclassified; refusing if empty or unhosted with no height), defaults `height_m` from `Spaces::Settings.default_height_m`, and updates `last_height_m` when `height_m` is explicit (last wins) | Matches existing Space authoring defaults while allowing stacked mezzanines and unhosted Spaces |
| #794 | `zones.draw` creates the first Building Version (`"Building"`) on an unversioned Model and migrates `:version`-home records; `spaces.draw` uses the active Building Version when versioned or the Model root otherwise | Matches `zones.make` first-version behavior without forcing a Building Version for standalone Spaces |
| all | PRs merge on offline checks while the screen is locked; their SketchUp rows are owed to one sitting | The lid was closed at 09:43 on 2026-12-16, and a locked screen loads no extension |
| all | Reviews run without the script's Claude verification pass | The `claude` CLI login expired and only Ed can renew it; each finding is checked against the code by the stage instead |

## Held for Ed

- OE-U2, in the [opaque wall elements plan](../../archive/opaque-wall-elements/PLAN.md): PHX reads Honeybee Doors as opaque
  components. It changes the results of any HBJSON that already holds opaque Doors, from any tool.
- PV-U2, in the [photovoltaics plan](photovoltaics/PLAN.md): PHX writes the location and utilization choices to the
  right METr keys. A WUFI XML that PHX wrote, converted to METr, would then switch to METr's own PV calculator.

## Host rows owed

- #791, `RI03` to `RI06`, the panel and the native file picker (API 1.193), on synthetic projects only. `RI03`, `RI04` and
  `RI06` can use one saved project and a later version of it, written from `tests/support/ph_navigator_project.rb`.
  1. `RI03`: in a Model with two Assemblies, **Library > Import from library > Add a file**, pick the project, clear the
     tick beside **Assemblies** and choose **Import**. The notice gives the count, the Assemblies and Materials are as they
     were, and one Undo removes every Window Type, Frame, Glazing and Psi-Install Type it added.
  2. `RI04`: place a Window of an imported Type and assign an imported Assembly to a Face. Change a Material here, then
     **Use a newer file** with a version that changes that Material, an Assembly's Layers and the Type's size. The Material
     reads **Changed in both** and **Import** waits for it. Import, check the Face and the Window follow, then one Undo.
     A file of another project is refused with nothing changed.
  3. `RI05` needs a Model made with the one-time script, which this repository no longer holds. Check out `03dc89ec`, a
     commit on `main` that still has it, in a separate worktree, and write the synthetic project
     (`tests/support/ph_navigator_project.rb`, `project`) to a JSON file. In SketchUp with a build that has the Library,
     open a new file, load `tools/examples/authoring/ph_navigator_catalog_handoff.rb` from that worktree in the Ruby
     Console, run `handoff = PhComposerPhNavigatorCatalogHandoff`, `review = handoff.plan(path)` and
     `handoff.import(path, expected_digest: review.fetch("digest"))`, and save the SKP under `_private/`. The script's page
     at that commit, `docs/PH_NAVIGATOR_CATALOG_HANDOFF.md`, gives the same steps. Then reopen it on the current build and
     import the same JSON file: the review says 9 records already match and will be linked. After the import, rename one
     Material and compare again: it is found by its source and reads **Edited here**.
  4. `RI06`: in a new Model, import the project with **Set as the Model's default installation** ticked. The Psi-Install
     Types tab shows it as the default and **Depth** with an amber mark; with a Window placed, the Export tab warns about the
     install depth of 0. Type a depth: the mark and the warning go. One Undo of the import takes back the default as well.

- #949, `CT01`, bridge only (API 1.188): extraction and preflight beside 1,000,000 Edges in a Group nobody marked, at most
  1 s over the same Model without them and with the same document. The recipe is
  [Export beside unmarked drawings](../../../tools/hostkit/INTERACTION_PERFORMANCE.md#export-beside-unmarked-drawings).

- #764, the WUFI-Passive export, on the mixed-use fixture (`tools/hostkit/mixed_use_fixture.rb`):
  1. `WX01`, SketchUp with the panel: the Export tab offers **Export WUFI-Passive…** after **Export METr…**, and its line
     says to use it for projects already in certification with WUFI-Passive. **Worth checking for WUFI-Passive** names each
     Phius 2024 Segment. The export writes `name.wufi.xml`, `name.hbjson` and the report with one stem. Export METr in the
     same session, then both again: each exporter's two files differ only in the date PHX writes.
  2. `WX02`, WUFI-Passive on Windows: the file opens with no edit and both cases calculate with no error. The certification
     program reads Phius 2021 CORE. Then set one Segment to **Calculated by METr from climate data**, export again, and
     record what WUFI-Passive shows for its four space conditioning limits: PHX writes selection 1 beside honeybee-ph's
     default limits, and what WUFI-Passive does with it has not been read.

- #786, opaque doors and through-wall equipment (API 1.192) — **Passed 2027-01-01** on SketchUp 27.0.300 and live METr v.1.98/2.75 (`OE01` to `OE05`, [evidence](../../native-acceptance/evidence/opaque-wall-elements-2027-01-01.md), after [#1122](https://github.com/ph-composer/ph-composer-skp/issues/1122) / [PR #1123](https://github.com/ph-composer/ph-composer-skp/pull/1123)). Original checklist kept below for reference:
  `uv run tools/hostkit/host_bridge.py eval 'load "<repo>/tools/hostkit/opaque_elements_check.rb";
  PhComposerMixedUseFixture.build!'`, then `eval 'PhComposerOpaqueElementsCheck.setup'`.
  1. `OE01`, bridge only. `setup` returns, for the entry, one `PhComposer_Window_Opaque` and one `PhComposer_Window_Glass`
     pane, and for the sleeve one opaque pane; `blocking` and `unit_findings` empty. `hosts` lists two Walls of 18 m²: one
     with 1.05 glazed, 2.1 opaque and 14.85 net, one with 1.5 opaque and 16.5 net. The sleeves' Wall has a `sketchup_face_area_m2`
     of 16.5, which shows it is cut. Record the entry's Wall: its panes lie on the Face's edge, where no area has been
     measured, so look at the Wall from outside. Then `eval 'PhComposerOpaqueElementsCheck.door_as("through_wall_equipment")'`:
     the same panes and areas, and `u_opaque_w_m2k` 2.839. `eval 'Sketchup.send_action("editUndo:")'`, then in a call of its
     own `eval 'PhComposerOpaqueElementsCheck.report'`: `u_opaque_w_m2k` 1.2 again. Close without saving.
  2. `OE02`, panel, after OE-03: Window Types tab, a new Type, **Export as** Opaque door, **U-value** Rated, 1.2. The header
     shows Uopaque and no Uw, and the drawing is solid with no frames. Place it with its sill on the floor line. One Undo
     removes it and Redo returns it.
  3. `OE03`, panel and native gesture, after OE-03: place one sleeve, then Move with Copy and `4x`. Change the Type's
     U-value: `eval 'PhComposerOpaqueElementsCheck.report'` has no `window.copy_id_pending`, and `ph_composer.windows.units.all`
     gives the five sleeves five ids.
  4. `OE04`, panel, after OE-03: `eval 'PhComposerOpaqueElementsCheck.door_as("window")'`, then set the element to Opaque
     door in the panel. Both elements stay where they are, the door turns solid, Uopaque joins Uw in the header, and one
     Undo returns the door to glass.
  5. `OE05`, METr. The bridge part needs no panel: after `setup`, `eval
     'PhComposerMixedUseFixture.start_metr_export!("<repo>/_private/host/oe05/rated.hbjson")'`, then poll
     `PhComposerMixedUseFixture.export_status` in calls of their own. In METr: the door has **Exterior door** ticked and the
     sleeves do not, Retail Shop's east and north Walls are 14.85 and 16.5 m², the installation thermal bridges are listed,
     and it calculates. For the comparison, give the entry's door the fixture's frame and a panel with a g-value of 0, export
     it once as an opaque door From frame and panel and once as a window, and record the difference in annual demand.

- #794, bridge only (API 1.177), in a new unsaved file with SketchUp showing it:
  1. Call `ph_composer.zones.draw` with a basement (`-3..0`) and an upper concave L-shaped Zone (`0..3`) with an
     open Group on the Model; verify the edit context closes, both Zones sit inside the first Building Version
     `"Building"`, all normals point outward (basement roof `+Z` at `Z = 0`!), every created Group/Face/Edge is
     Untagged, `Group#manifold?` is true, and one Undo restores the empty unversioned file.
  2. Call `ph_composer.zones.solve_adjacency` on the two stacked Zones; verify the shared horizontal Face splits
     cleanly into a `current` Surface pair with zero findings.
  3. Call `ph_composer.spaces.draw` with two adjacent edge-sharing Spaces plus a concave L-shaped Space (omitting
     `base_height_m` on one hosted in a Zone); verify each Space is its own Group with `+Z` floor normal, locked
     Volume, Untagged geometry, and one Undo removes all three.
  4. Record elapsed time in SketchUp for drawing 27 Zones in one `zones.draw` call and 30 Spaces in one
     `spaces.draw` call, and check `~/Library/Logs/DiagnosticReports/` for no new SketchUp report. Close without saving.

- #781, on a synthetic model with two Building Segments, one residential and one non-residential:
  1. In the first Segment's settings, **Phius certification**, type the four space conditioning limits and a source energy
     limit, each with a source, and Save. Set the second to **Calculated by METr from climate data**: its four fields grey
     out and the note says to check against the Phius calculator. The Export tab warns on the second Segment.
  2. Export METr and load it in METr by hand (do not store it). The first Variant's PH case, Target data tab, shows
     "User defined" and the typed limits in its units. The second shows "Calculate from climate data": record what
     METr shows for the four limits, or that it calculates none, with the climate data PHX writes
     ([PHX#245](https://github.com/PH-Tools/PHX/issues/245)).
  3. The Export report's Performance limits table gives the typed limits in the user's units, "Calculated by METr" for the
     second Segment, and the source energy limit with its unit.

- #807, on a synthetic model with a non-residential Building Segment and a Zone whose one Space is weighted 0.6:
  1. Assign a Program with 5 W/m² lighting. **Zones > Programs** shows Lighting (W) as 5 × the iCFA column, not × the
     Spaces' floor area; the Lighting header's tooltip says iCFA and names EnergyPlus.
  2. Export METr: the Export report's "Floor area and volume for Program values" says a lighting density multiplies iCFA
     in METr and the gross floor area in EnergyPlus.
  3. Load that METr file by hand (do not store it). The Zone's lighting rows give 5 W/m² over the Space's iCFA, the
     number on screen, not over its unweighted floor. The round trip test checks what PHX writes, not what METr computes.

- #769, on a model with a heat pump and an electric heater in one Segment (a copy of any multifamily model works):
  1. Zones tab, the Segment's settings, **Heat pump**: enter 50, Save. The Blended result reads 50 % (entered), the
     Export tab warns, and one Undo returns it to automatic.
  2. Set two heaters in that Segment to 10% and 20%, share automatic. Export METr, import the file and calculate: no
     "Space heating, sum of coverage not equal 1". Repeat with 30% and 35%: those sum to 0.9999999999999999 in the
     order PHX writes them, which shows whether METr has a tolerance.

- #790, in a file with a Building Version whose Building Group is moved or rotated:
  1. Passed through the API with the Building Group unmoved; not run with it moved or rotated, or from the menu. At the
     model root, draw a floor Face beside the building and choose **Create Space** from its context menu. The
     Space is in the Spaces table, its Group is inside the Building Group, the floor has not moved, and its Volume has
     no `space.volume_moved`. One Undo returns the loose Face.
  2. Repeat with the Face drawn in an open plain Group beside the building. No earlier measurement covers placing a
     Group from one open context into another closed Group.
  3. Draw a Space inside the building, then cut it and paste it in place at the root. The Export tab names it; its
     Locate frames it; `ph_composer.spaces.adopt_outside` returns it to the table where it stood, and one Undo
     takes it back out. Repeat once with the Building Group open: the floor must not move.
- #779, on a model with a Building Segment whose Zones are on two or more Levels: in the Segment's settings, **Phius
  certification**, the line under **Number of floors** names that many Levels, and the Export report's Building Segments
  section gives the number entered.
- #795, on a model with a Zone whose Spaces cover less floor than its Floor Faces:
  1. Zones tab, **Programs**: the tooltip on **Ventilation** names the gross floor area, which is the sum of the Zone's
     Floor rows in `ph_composer.zones.faces.all`. The report's **Floor area for Program values** lists the same area.
  2. With the panel open on the Programs view of the largest model at hand, reclassify one Floor Face as Wall and
     undo it. The area follows both times, and the panel refreshes about as fast as it does on the Geometry view.
     Repeat with the Mechanical tab open.
- #806, on a synthetic model with a Building Segment on the residential default, one Zone whose Space fills about half of
  it, its Spaces with no airflows of their own, and a Site climate:
  1. `ph_composer.programs.zones` gives that Zone a `room_volume_m3` equal to its width x depth x height, larger than its
     `net_volume_m3` in `ph_composer.spaces.all`, and `ventilation_m3h` equal to 0.4 times it.
  2. Zones tab, **Programs**: **Gross volume** shows that volume, and the tooltip on **Ventilation** names it.
  3. Export HBJSON and METr. The report's **Floor area and volume for Program values** lists the same volume, and the
     `dVFrSup` values of that Zone's rooms in the METr file sum to the airflow on screen.
  4. Raise the Zone Group 1 m, then erase its roof Face. Both cells show "?", and
     `ph_composer.programs.export_preflight` has one `programs.zone_volume_open` row. One Undo clears it.
  5. Flip a copy of the Zone along X and Refresh: **Gross volume** shows the same number, with and without a split wall, and
     the report names neither Zone under its volume table.
  6. On the largest model at hand, with the Programs view open, reclassify one Face: the panel refreshes about as fast as
     before.
- #774 and #674, the new PHX and honeybee-ph. Headless Chromium 137 already converts a synthetic model with the shipped
  wheels; these need SketchUp, then METr:
  1. In SketchUp, export METr from a small synthetic model with a named station and two Building Segments, and with one
     trunk, a branch and a twig, Demand recirculation off. The report names PHX 1.61.22 and honeybee-ph 1.33.86.
  2. Load the METr file by hand (Project, Locally, Load; do not store it). In each case the climate's **Name** is the
     station's. That closes #674.
  3. In the hot water distribution, demand recirculation is off. Calculate with it off and then on, under the unit
     method, and note whether the results differ: that tells what earlier exports got wrong.
  4. Turn Demand recirculation on for the trunk, export and load again. It is on for the distribution and the trunk.
- #773, on a synthetic model with two Building Segments that have no certification settings:
  1. `ph_composer.certification.segment.get` gives `program` `phius_2021_core` and `stored` false for both. The settings
     list Phius 2024 CORE and Phius 2024 ZERO first. Set one Segment to each and export METr. The report names both
     programs and says that WUFI-Passive gets the Phius 2021 ones. The second case's `certCri` is 10; 9 for the first has
     been seen.
  2. Load that METr file by hand (do not store it). Each case shows PHIUS CORE 2024 and PHIUS ZERO 2024 as its program.
- #775, on a synthetic model with one Hot Water System and two Piping groups renamed "Unit A" and "Unit B", each with a
  trunk, a branch and a twig:
  1. The Schedule names the branches and twigs as it does the trunks, down to "Unit B Twig 1". Note the `identifier` values
     in `ph_composer.piping.schedule`, rename "Unit B" to "Unit A" and Refresh. Its trunk is
     "Unit A Trunk 2" and no identifier changed. One Undo returns the name.
  2. Export METr and load the file by hand (do not store it): the hot water distribution lists "Unit A Trunk 1" and "Unit B
     Trunk 1". Repeat with a group name of about 100 characters and note whether METr shortens it.
- #802, on a synthetic model with two Building Segments, A on Phius 2024 CORE and B with no certification settings:
  1. In the settings, the blank **Grid electricity** field shows 2.014 under Phius 2024 CORE and 1.832 under Phius 2021
     CORE. `ph_composer.certification.segment.get` gives B an electricity row of 1.832, not entered, and B's
     `cliLoc.pEud[5]` in the METr file is 1.832.
  2. Enter 2.1 for B. One Undo clears the mismatch warning.
  3. Load the METr file by hand (do not store it). Each case's source energy factors are at User defined with those
     numbers.
- #783, on a synthetic model with one Hot Water System serving a Building Segment, no calculation method set:
  1. In the panel, which has not been tried: Mechanical tab, **Hot Water**, **Systems**: **Fixtures** reads Low flow
     (default). Choose Standard flow: the info mark says METr gets low flow. Set **Calculation method** to Piping per
     unit: the mark goes. Each is one Undo step.
  2. Choose User defined: the form asks for the number; 1.2 is refused and 0.9 is saved. One Undo returns Standard flow
     with no number, and one Redo brings 0.9 back.
  3. Load a METr file exported with Standard flow (do not store it). METr shows Standard flow, and the effectiveness it
     shows or calculates with is 1.0.
- #771, on a synthetic model with two Ventilators, each serving a Zone:
  1. Mechanical tab, **Ventilation**, **Ventilators**: **Summer bypass** reads Yes (default) on both. Set the first to No.
     `ph_composer.mechanical.ventilators.list` gives it `has_summer_bypass` false and the second none. One Undo returns
     Yes (default) and one Redo brings No back.
  2. In the Segment's settings, **Mechanical**, the mode is labelled **Summer heat recovery** and reads Always.
  3. Export HBJSON and METr. The report's Ventilators section reads No and Yes (not entered), and the METr file has
     `noSByP` true on the first unit and false on the second.
  4. Open a model saved before this change that has Ventilators and saved mechanical settings: both read as before, and
     it exports.
- #772, on a synthetic model with one Hot Water System serving a Zone and one electric Hot Water Heater on it:
  1. Mechanical tab, **Hot Water**, **Heaters**: **Rating** reads None. Choose UEF, tank: the form asks for the number. 3.5
     is refused; 0.93 is saved, and the cell's tooltip gives a performance ratio of 1.052 from an EF of 0.95. One Undo
     returns None with no number, and one Redo brings both back.
  2. Export HBJSON and METr. The report's Rated electric water heaters section lists it. In the METr file the heater has
     `selES` 6, `perfHG` about 1.0523, and `pEF` and `eCO2` equal to that case's `cliLoc.pEud[5]` and `CO2ud[5]`.
  3. Set the Segment's program to Phius 2024 CORE and export again: `pEF` is 2.014. Clear the Rating and export again: the
     heater is electric resistance, as before.
  4. Serve a Zone of a second Segment, left at Phius 2021 CORE, with the same System and set the Rating again. The Export
     tab stops on `mechanical.hot_water_factors_differ` and its Locate opens the heater.
  5. Load the file from step 2 by hand (do not store it). METr shows the heater as User defined with those numbers.

- #784, on any synthetic model:
  1. Climate tab: **Project details** follows Site location and reads None entered. **Edit Project Details…**, type an
     invented building name and client email, **Save**: one Undo step, Change Project Details; Undo clears both, Redo
     returns them. At 360 x 520 the dialog scrolls to Save.
  2. Export HBJSON and METr. The report's Project details section reads "Building: Name" and "Client: Email", with no
     value; the METr file's `projD.bN` and `cEmail` hold them. Neither value is in the report, in
     `host_bridge.py diagnostics` or in a support report.
  3. Ed loads that METr file by hand (do not store it): the building's name and the client's email show, and the
     project name reads Project.
  4. Enter an invented project name, a year of construction, tick **Owner = Client** and enter a license number, then
     export METr again: `projD.pN`, `bYCon`, `oIsC` and `rLic` hold them. Ed loads it by hand: METr shows the project
     name, the year, Owner = Client and the license number.

- #770, on a synthetic model with a heat pump that cools in a Building Segment:
  1. `ph_composer.mechanical.heat_pumps.blended` gives the Segment `result.export.dehumidification` with `used` true,
     `annual_cop` 1.2 and `cop_entered` false, and the Blended result reads "Dehumidification: on, COP 1.2 (Phius default)".
  2. Zones tab, the Segment's settings, **Heat pump**: enter a **Dehumidification COP** of 1.5, Save. The Blended result reads
     1.5 (entered); one Undo returns the default and one Redo brings 1.5 back. Clear the checkbox: the COP field turns off.
  3. Export HBJSON and METr with it on. The report's Dehumidification section lists the Segment, and the METr file has
     `dehumC` true, `dcopC` 1.2 and `udhlC` false.
  4. Load that METr file by hand (do not store it) and calculate. Under the cooling distribution, Dehumidification is
     checked with a COP of 1.2, and METr raises no coverage error for it.
  5. Open a model saved before this change that has a heating coverage entered: the share reads as before, dehumidification
     is on at the default, and it exports.
- #799, on a synthetic model with two Zones that share a wall:
  1. Assemblies tab, the Builder: set an Assembly's exterior choice to **Interior**. The far side reads Interior with the
     same film as the near side, and one Undo returns the old choice and U-value. Assign it to one side of the solved pair:
     the Export tab has no exterior condition warning for that Face.
  2. Draw a Space 0.3 m past its Zone's floor edge, with no Wall Assembly: the Export tab does not name it. Assign the
     Zone's Walls an Assembly 0.2 m thick: it does.
  3. Climate tab, **Climate Data on This Computer**, **Add Folder**: the name is asked for first, then the folder chooser
     opens in front, and the row has the typed name. Cancel the chooser once: nothing is added.

- #782 FI-01, on a synthetic model with two Zones in one Building Segment, each with a Ground floor, and no Panel
  section yet (the settings section comes with FI-03), so every step is a bridge call:
  1. The Export tab warns `foundation_interface.missing` for the Segment. Save
     `{"interfaces": [{"type": "slab_on_grade", "values": {"floor_area_m2": 50, "floor_u_w_m2k": 0.2,
     "exposed_perimeter_m": 30}}]}` through `ph_composer.zones.save_segment_settings`: the warning goes, and one Undo
     brings it back.
  2. Since FI-02 a null value follows the Model, so save two Slab on grade interfaces, the second with
     `floor_u_w_m2k` null: `foundation_interface.value_missing` names the floor U-value and says two interfaces could
     cover these floors, and the METr file holds only the first. Remove the second and export METr: the heated zone's `lFoundPH` holds one entry with `typFound` 3,
     `flSArea` 50, `posPerIns` 1 and `flSlabTs` 6.
  3. Load that METr file by hand (do not store it) and calculate. The case lists one Slab on grade with those values.
     Give one Wall an Attached zone, export and load again: the attached zone lists no foundation.
- #782 FI01 (FI-02, [PR #835](https://github.com/ph-composer/ph-composer-skp/pull/835)), bridge only, on a synthetic model: two Zones side by side in one Building Segment,
  each 5 m by 8 m by 2.5 m (10 m by 8 m together), floors and outside Walls Ground, the shared Wall a Surface pair,
  ceilings Outdoors, and one Assembly 0.3 m thick on every Face. Read its construction resistance R from the Assembly
  editor's thermal block (`r_construction_m2k_w`).
  1. `ph_composer.foundation_interface.segment.suggest` with the Segment's id and `["heated_basement"]`:
     `floor_area_m2` 69.56, `exposed_perimeter_m` 33.6, `depth_below_grade_m` 2.5, `floor_u_w_m2k` 1 / (R + 0.17)
     and `wall_u_w_m2k` 1 / (R + 0.13) to 4 places, both Zone ids, `floor_count` 2, `wall_thicknesses_m` [0.3] and
     `unreadable` null. With `["slab_on_grade"]`: 80 and 36.
  2. Save that Heated basement with every value null and export METr: the heated zone's `lFoundPH` holds `flSArea`
     69.56, `flPer` 33.6 and `bmentDepth` 2.5, and the report's Foundation table says Model for each value.
  3. With the panel closed, time `segment.suggest` three times on the 200-Zone building-versions file (`large-v1`).
     Offline it took 126 to 149 ms on a synthetic copy. Over 1 s, the plan reads only the Segment's Zones and their
     neighbours.
- #782 FI-02b ([PR #837](https://github.com/ph-composer/ph-composer-skp/pull/837)), bridge only, panel closed, on an unsaved copy of the 27-Zone multifamily model on the PR
  head: time `ph_composer.foundation_interface.segment.suggest` five times with its Segment's id and
  `["heated_basement"]`, then with all three types. Before, 1,017 to 1,076 ms median; the target is under 200 ms.
  The `values` match main's, and `unreadable` is null. Then time `ph_composer.foundation_interface.export_preflight`
  three times, and once `segment.suggest` on `large-v1`.
- #782 FI-03 ([PR #839](https://github.com/ph-composer/ph-composer-skp/pull/839), the Foundation section), on a synthetic model with two Zones in one Building Segment, each with a
  Ground floor and Ground Walls, and one Assembly on every Face. Cases FI02 to FI05 in
  `planning/native-acceptance/cases.json`:
  1. FI02. Zones tab, the Segment's settings, **Foundation**: the line gives the Ground floor area. **Add foundation
     interface** starts a Heated basement whose blank values show the Model's numbers (bridge: they equal
     `segment.suggest`). Type a depth, Save, reopen: the depth is there. One Undo removes the interface; one Redo
     brings it back.
  2. FI03. Change one Ground Wall to Outdoors and reopen the settings: a blank depth shows the new number and a typed
     one stays as typed.
  3. FI04. On a second Segment with Ground Faces and no interface, the Export tab warns `foundation_interface.missing`;
     its **Locate** opens that Segment's settings. Add an interface there and Save: the warning goes.
  4. FI05. Give one Wall an Attached zone and export METr. Ed loads the file by hand (do not store it): the types and
     values arrive once, on the heated zone only, and METr calculates. (FI01 to FI05 passed 2026-12-19, [evidence](../../native-acceptance/evidence/foundation-interface-2026-12-19.md).)

- #765 (superseded): on a synthetic model with a non-residential Building Segment of two Zones, each on a Program with people:
  1. Zones tab, the Segment's settings, **Occupancy**: verify there is no manual **Average occupants** / **Source** input, and no `programs.average_occupants_missing` warning.
  2. Export METr with the category non-residential: `loadsZ.nOcc` matches the 24-hour program-derived average and `lPersZ` rows keep each Zone's design occupancy.
  3. Ed loads that METr file by hand (do not store it): the occupant quantity matches the schedule-weighted average, and the rooms' people are as on screen.
- #785 MF01 (MF-01), bridge only, on a synthetic model: one residential Building Segment with four Zones, each with one
  Space on its floor: Apt 1 (5 × 8 m) and Apt 2 (6 × 8 m), each its own Dwelling of one unit with 1 and 2 bedrooms on
  the residential default, Corridor (2 × 20 m) and Laundry (3 × 4 m) in no Dwelling.
  1. `ph_composer.programs.common_areas.list`, then `ph_composer.programs.common_areas.assign` with the Corridor's
     reference and `{"type": "indoor_corridor", "occupancy_sensor": true}`, then the Laundry's with
     `{"type": "common_laundry"}`. Each is one Undo step named "Assign Common Area"; Undo and Redo the first.
  2. `ph_composer.programs.multifamily_loads.get` with the Segment's id: `method` multifamily, interior lighting
     `calculated_kwh` 3044.63 (`kwh` 3045), exterior lighting 49.47 (49), plug loads 1515.98 (1516), garage and plug
     loads outside 0. The interior parts are Dwellings 555.33 and common areas 2489.30.
  3. Save with `ph_composer.zones.save_segment_settings` the payload with `elevators` `{"stories_served": 3,
     "annual_kwh": null}`: plug loads 3425.98, elevator 1910. Save, quit, reopen: the types and settings read the same,
     and `export_preflight` has no `extension.` or `export.blocked` row.
- #785 MF06 (MF-02, [PR #840](https://github.com/ph-composer/ph-composer-skp/pull/840)), bridge only, on MF01's model after its three steps:
  1. `ph_composer.programs.export_preflight` has no `programs.multifamily_` row.
  2. Export METr. The Segment's case has no `lHomeDev` row of `tHdev` 13 to 16, and three of 17 and 18, each
     `quantity` 1 with its kWh in `enDrU1`: `Interior` 3045 (`inCondSp` true), `Exterior` 49 (false) and `Plug loads`
     3426 (true). The appliances read quantity 2. The report's Lighting and plug loads table reads 3045, 49, 0, 3426
     and 0.
  3. Clear the Corridor's type with `ph_composer.programs.common_areas.assign` and `{"type": null}`: the preflight
     has one `programs.multifamily_common_area_missing` naming its Space. Export again: interior lighting falls by
     the Corridor's 1697.25 kWh, to 1347.

- #792 GS00 (GS-01), bridge only, on the PR's head, from the building-versions files (`tools/hostkit/versions_fixture.rb`):
  1. Open the small one-version file (3 Zones). `uv run tools/hostkit/host_bridge.py eval "require
     \"$PWD/tools/hostkit/grade_plan_check.rb\""`, then `eval 'PhComposerGradePlanCheck.holed_plane'`. It draws one
     Face at the root, sloping 0.8 m + 1% along red, with a hole exactly round the building, which the host
     triangulates. Expected: `cut_walls_match_the_plane` and `only_windows_left_whole` true: every exterior wall `cut`,
     or `left` with `grade.component_below` where a Window reaches below the plane. Close without saving.
  2. Open the 200-Zone one-version file. `eval 'PhComposerGradePlanCheck.terrain'`, then `eval
     'PhComposerGradePlanCheck.time'`. Expected: each of the three `height` and three `surface` reads under 1 s
     (offline stub 0.24 s and 0.57 s), `total` the same for both. Over 1 s, report it: the plan then computes lines only
     for walls whose box meets the surface's heights. Close without saving.

- #792 GS01, the one clause not run on 2026-12-16: after `GradeWalkthrough.split_height(1.8)` twice, the Edit menu's
  Undo reads "Split Walls at Grade" once (read the menu by window capture; no click).
- #792 GS05 (GS-03), bridge only, on the PR's head, in a new unsaved file: `uv run tools/hostkit/host_bridge.py eval
  "load \"$PWD/tools/examples/authoring/grade_walkthrough.rb\"; GradeWalkthrough.setup"`, then `eval
  'GradeWalkthrough.split'` (GS01 left it: 9 cut, the north wall `left` with `grade.component_below`). Expected in every
  step: `face_ids_unique` true; both Zones `manifold` true, every Edge in the Zone bounding exactly two Faces
  (`Group#manifold?` reads false for a Group holding opening components); both south Windows `host_side` `above` or
  null, `host_boundary` `Outdoors`, `glued_to` a wall Face of the box and `origin_m` as setup printed.
  1. `eval 'GradeWalkthrough.split_height(1.4)'`: `split` `completed committed`; every wall of an earlier cut is two
     pieces again, one `cut_id` per wall, the box's south wall 6 x 1.4 = 8.4 m2 below, and the north wall still left
     whole with `grade.component_below`; `tagged_edges` count 2, `total_length_m` 3.0. Run it again: `completed none`.
  2. `eval 'GradeWalkthrough.split_height(0.5)'`: joined and cut lower; each wall's piece above keeps the Face id it had
     above in step 1, and the same below.
  3. `eval 'GradeWalkthrough.split_height(-1.0)'`: 10 walls, each one Face, `Outdoors`, `grade` null, the box's south
     wall 6 x 3 = 18 m2 gross; `tagged_edges` count 1, `total_length_m` 3.0 (the halves heal). This step settles the
     unmeasured merge: record which piece's persistent id each wall kept.
  4. `eval 'AuthoringExample.undo'`, then `report`: as step 2 left it. Close without saving.
- #792 GS06 and GS07 (GS-04), panel, on the PR's head, after GS05's setup and split in a new unsaved file:
  1. GS06: Zones tab, the **Split walls at grade** icon in the page header. **Drawn surface**, select the sloped grade
     Group in SketchUp, **Use selection**: the dialog names the Group, the summary reads the walls, and the viewport
     shows the grade line, solid on the cut walls and dashed on the box's north wall. **Split walls**: the notice reads
     "Split N walls." Choose **Select Ground walls**: record whether SketchUp shows every Ground piece of both Zones
     selected. Edit > Undo once returns the walls.
  2. GS07: select the box's south wall pieces in SketchUp, **Leave out selected walls**, **Split walls**: one Outdoors
     Face, left out. Reopen, change **Height** to 1.6 m and split: that wall stays whole and Outdoors. Escape and
     **Cancel** clear the line; with the dialog open, move a Zone natively: the line goes and comes back for the new
     revision. Close without saving.
- #856, panel, on the PR's head, after GS07's step 2 (a south wall piece left out and split): choose **Select Ground
  walls** in the notice at the Model root. Record whether SketchUp shows the Ground pieces of both Zones selected; if
  not, the warning notice gives the count it did not select. Open one Zone Group natively and choose it again from a
  new split's notice: the other Zone's Ground walls are named as not selected.
- #792 GS04 (GS-02), bridge only: on the 200-Zone building-versions file, `eval "require
  \"$PWD/tools/hostkit/grade_plan_check.rb\""`, then `eval 'PhComposerGradePlanCheck.time_split'`. Expected:
  `split` `completed committed`, `summary` `cut` equal to `grade.plan`'s at 1 m. Report `seconds`; over 10 s,
  report it before relying on the split on large models. Close without saving.
- #318 `BE01`, bridge only: one saved Model, two fresh processes, one build. The offline tests and the headless Chromium
  check cover the translation; this checks what only the host can, that SketchUp hands it the same extraction after a
  relaunch.
  1. `launch _private/host/be01.skp --fresh-from _private/host/<blank>.skp`, then
     `eval 'load "<repo>/tools/hostkit/mixed_use_fixture.rb"; PhComposerMixedUseFixture.build!'`, `save` and `quit`.
  2. `launch _private/host/be01.skp`, load the fixture file again without `build!`, then
     `eval 'PhComposerMixedUseFixture.start_metr_export!("<repo>/_private/host/be01/a.hbjson")'`.
  3. In calls of their own, repeat `eval 'PhComposerMixedUseFixture.export_status.dig("value", "outcome")'` until its code
     is `export.complete`, then `quit`.
  4. Repeat steps 2 and 3 from a new `launch`, writing `b.hbjson`. `swap` does not count: it keeps the process.
  5. Expected: `cmp a.hbjson b.hbjson` prints nothing, and `a.metr.json` and `b.metr.json` are equal as JSON without
     `projD.date`. If the HBJSON differs, compare the extractions first: a difference there is Ruby's.

## Mixed-use acceptance (MU01)

Synthetic overhanging two-Segment fixture built by `tools/hostkit/mixed_use_fixture.rb` (`Apartments` residential
overhanging 2.0 m south over `Retail` non-residential, both Phius 2024 CORE, `36.0 m²` shared floor/ceiling pair,
`Retail` slab on grade, separate mechanical systems and airtightness inputs). Assertions:

1. `sketchup-export-both-certified`: Build with 0 blocking findings and 0 warnings, save, reopen, and export HBJSON,
   METr JSON, and report (plus offline `PHX.to_WUFI_XML` inspection). Confirm both Variants, `(1, 1)` shared separation,
   mutual `<Other Segment> Shading`, `Retail` `nOcc == 2` (`7.2` design people), `468 kWh/yr` process load,
   `Apartments` multifamily loads (`2` units, `5` occupants), foundation isolation, and report row
   `Apartments / Retail | 2 | 36.00 | Zone 1 (code 1) | Excluded`.
2. `sketchup-toggle-uncertified-undo-redo`: In SketchUp panel, uncheck **Included in Passive House certification** on
   `Retail`, Save (confirm **Not certified** tag), Undo (`super+z`, tag clears), Redo (`super+shift+z`, tag returns),
   then export `retail-uncertified` and confirm `(1, -3)` shared exposure, `Apartments` `tightEnv50` drop for
   `+36.0 m²`, and report row
   `Apartments / Retail (not certified) | 2 | 36.00 | Space with the same inner conditions (code -3) | Included`.
3. `metr-load-both-certified`: Load `both-certified.metr.json` locally in METr (never cloud-synced), calculate both
   `Apartments` and `Retail` with 0 errors and 0 manual edits for the split, and record loads, shading factors,
   foundation isolation, demands, peak loads, site energy, and finite source energy.
4. `metr-load-retail-uncertified`: Load `retail-uncertified.metr.json` locally in METr, confirm that `Apartments` is its
   only case, that `Space with the same conditions` adds `387.5 ft²` (`36.0 m²`) to `All components` and that
   `Retail Shading` is present, and calculate it with 0 errors. Until PR #942 `Retail` was a second case, and both
   calculated.
5. `sketchup-none-certified-blocks-metr` (since PR #942): With no Building Segment certified, confirm that the Export tab
   disables **Export METr** with its reason and keeps **Export HBJSON** enabled, and that a METr export is refused.

Passed 2026-12-20 on SketchUp 26.1.188 (`59d1172d080b`, `build 73b69a3f4820`, `PHX 1.61.31`, [PR #932](https://github.com/ph-composer/ph-composer-skp/pull/932)), live METr v.1.98/2.75, and Windows `WUFI-Passive V.3.6.0.1` desktop in Parallels ([evidence](../../native-acceptance/evidence/issue-768-mixed-use-2026-12-20.md)). Issue #768 closed. Passed again 2026-12-22 with assertions 4 and 5 as above, on `honeybee-ph 2.0.3` and `PHX 2.1.3` ([evidence](../../native-acceptance/evidence/honeybee-ph-2-2026-12-22.md)).

## Host results, 2026-12-16

SketchUp 26.1.188, on unsaved copies of a 27-Zone multifamily model, API 1.138 unless a row says otherwise. METr values
were read from the exported file; no file has been loaded in METr.

- #777, on [PR #800](https://github.com/ph-composer/ph-composer-skp/pull/800) at d559e4ce: preflight is ready with nothing
  blocking and no overhang or overlap row, and the HBJSON and METr export completes with every Aperture in the HBJSON.
- #769: the Segment's heating coverage sums to exactly 1 in the METr file, with no coverage finding.
- #790: a Face at the model root became a Space inside the Building Group with its corners where they were, through the
  API. One Undo restores the Face.
- #779: the checks warn while the number of floors is blank. The entered number takes one Undo and one Redo and is
  `nFloor`.
- #773: Phius 2024 CORE is saved, with Undo and Redo, and exports as `certCri` 9; Phius 2021 ZERO beside it is 8.
- #802: 2.014 under Phius 2024 CORE. 2.1 entered on the other Segment exports as 2.1 with the mismatch warning, `pECO2`
  is 6, and the report lists both.
- #795: the Programs view has the gross floor area column, and its airflow matches the sum of METr's `dVFrSup` values.
- #774: demand recirculation is off on every distribution in the METr file.
- #674: the climate carries the station's name in both of its name fields in the METr file.
- #775: trunks read as their group's name and "Trunk 1" in the Schedule and in the METr file.
- #783, through the API: 1.2 is refused and 0.9 saved, with `sfeW` 3, `hwfeW` 0.9 and User defined (0.9) in the report.
  Unset gives 2 and 0.95.
- The Programs columns and the Building Segment settings dialog draw as intended in SketchUp.
- #787, on PR #810 at f155e953, API 1.140: the uncut copy makes 102 pairs in one Solve, all `current`, with no findings,
  the total area unchanged and all 27 Zones still solids. A second Solve has effect `none`, and one Undo returns every
  Face. The finished copy has no findings, where 0.2.0a5 gave 695. The six plate cases and both rectangle cases of
  `cut_walkthrough.rb` are as expected, each with a second Solve of `none`.
- #792 GS01 to GS03, on main at 5e2d367d (API 1.163), on the synthetic grade walkthrough: passed. The split took
  0.019 s; 9 walls cut into 9 Ground pieces below and 10 Outdoors above, Face ids unique, the north wall left with
  `grade.component_below`, the box's south wall 5.7 m2 below as planned (GS01). Both south Windows glued to the piece
  above, Outdoors, unmoved (GS02). The tagged corner Edge became two, 3.0 m in total (GS03). `Sketchup.undo` and
  `Sketchup.redo` from the bridge restored and reapplied every wall, id, glue and the grade; a second split at 1.8 m
  left both Window walls whole, and again answered `completed none`; save and reopen read the same. The recipe's
  `manifold` expectation was wrong for the box, whose Group holds opening components: `Group#manifold?` reads false
  there with 0 open Edges and none shared by three Faces. The walkthrough now counts Edges instead. The Edit menu's
  Undo label was not read, and stays owed.

- #789, before its PR merges. Load `tools/hostkit/underlay_fixture.rb` from the PR's branch for both builds, each in a new,
  empty, unsaved document with the panel closed:
  1. On `main` and on the branch, `PhComposerUnderlayFixture.build(100_000)`, then `measure(5)` in a later call. On `main`
     an edit is about 54 ms over a `build(0)` file and Make Zone about 1.4 s over it; on the branch all three medians
     are within 10% of `build(0)`.
  2. On the branch, `test_cost(5)`: `passed_by` is four times true, and `kept_reading` and `length` are well under 1 ms.
     `first_reading` is the cost after each Undo.
  3. In a fresh document, `build(100_000)`, then for each of `zone`, `grouped_edge`, `explode`, `swapped_component` and
     `face_at_the_same_length`: `plant(way)`, `compare`, `undo`, `compare`, `redo`, `compare`, each in its own call.
     `agree` is true every time. The first `passed_by` is false, then true, then false. `planted` rises by one with each plant, drops
     by one after `undo` and comes back after `redo`.
  4. By hand, with `compare` after each: unlock the first drawing, open it and paste a Zone Group into it; drag that Group out
     to the root and back in the Outliner; draw a Face in the drawing and make it a Zone. `agree` stays true.
  5. Close the document without saving, quit SketchUp, and check `~/Library/Logs/DiagnosticReports/` for no new SketchUp
     report.

## Stopped 2026-12-17

Ed asked the run to finish the phase in hand and stop at the next good break point. It stopped on `main` at
`b4842327`, after #861 (import time grows with the row count, #855) and #862 (installed-size ceiling, #858).

- **Done since:** [#804](https://github.com/ph-composer/ph-composer-skp/issues/804), the Spaces view's command for a Space outside the building.
- **Not started:** C8 [#796](https://github.com/ph-composer/ph-composer-skp/issues/796)
  (window comfort), C9 [#798](https://github.com/ph-composer/ph-composer-skp/issues/798) (CAD underlays), the marker half of
  [#797](https://github.com/ph-composer/ph-composer-skp/issues/797). In Group D, [#766](https://github.com/ph-composer/ph-composer-skp/issues/766) merged in [PR #924](https://github.com/ph-composer/ph-composer-skp/pull/924), passed SketchUp 26.1.188 and live METr v1.98/2.75 ([evidence](../../native-acceptance/evidence/issue-766-shared-segment-exposure-2026-12-20.md)), and closed 2026-12-20; [#767](https://github.com/ph-composer/ph-composer-skp/issues/767) merged in [PR #930](https://github.com/ph-composer/ph-composer-skp/pull/930) (with `PHX 1.61.31` via [PHX#254](https://github.com/PH-Tools/PHX/pull/254)), passed SketchUp 26.1.188 and live METr v.1.98/2.75 ([evidence](../../native-acceptance/evidence/issue-767-inter-segment-shading-2026-12-20.md), docs closeout [PR #931](https://github.com/ph-composer/ph-composer-skp/pull/931)), and closed 2026-12-20; [#768](https://github.com/ph-composer/ph-composer-skp/issues/768) merged Stage `768-01` in [PR #932](https://github.com/ph-composer/ph-composer-skp/pull/932), passed `MU01` on SketchUp 26.1.188, live METr v.1.98/2.75, and Windows `WUFI-Passive V.3.6.0.1` desktop in Parallels ([evidence](../../native-acceptance/evidence/issue-768-mixed-use-2026-12-20.md), [PR #933](https://github.com/ph-composer/ph-composer-skp/pull/933)), and closed 2026-12-20;
  C3 (#786) is research and a prototype only.
- **C7 [#791](https://github.com/ph-composer/ph-composer-skp/issues/791), RI-05's plan is rewritten (2026-12-17) and ready
  to build.** Ed answered RI-D28 with option A: Import runs the proposal's commit checks after its last item, so
  preview refuses a batch of resized Window Types that does not fit as invoke does.
  See [PLAN.md](ph-navigator-reimport/PLAN.md#ri-05-several-resized-types). RI-06 (the dialog) no longer waits on
  RI-05 and can be built first.
- **Follow-ups filed on the way:** [#829](https://github.com/ph-composer/ph-composer-skp/issues/829),
  [#831](https://github.com/ph-composer/ph-composer-skp/issues/831),
  [#860](https://github.com/ph-composer/ph-composer-skp/issues/860) (fixed in [PR #887](https://github.com/ph-composer/ph-composer-skp/pull/887)),
  [#888](https://github.com/ph-composer/ph-composer-skp/issues/888) (fixed in [PR #889](https://github.com/ph-composer/ph-composer-skp/pull/889); follow-ups: `ColourBy::Service#select_row` active-context filtering, and `faces.select` discovery description); PH-Tools/PHX#240, #241, #245 (METr's own limit
  calculation gets no HDD65, CDD50 or electricity price, and fixed design temperatures); PH-Tools/honeybee_ph#171, #177;
  PH-Tools/PHX#252, #253, #255;
  PH-Tools/honeybee_grasshopper_ph#108. #855's review left per-row scans in compare paging, Assembly replace and
  `Contributions.preserved!`.
- **Host rows owed:** every row under "Host rows owed" not marked passed, chiefly MF01 to MF06,
  GS00, GS04, GS06, GS07, the METr loads for #781's two choices and #784's project name, and #789's native
  gestures. GS01 to GS03 and GS05 passed on 2026-12-17; FI01 to FI05 passed on 2026-12-19.

## Resume

Read "Second run, from 2026-12-24" below. It replaces the order given in "Stopped 2026-12-17".

## Second run, from 2026-12-24

Ed asked for as many of the open issues as possible, from one conductor session, after the decisions they needed. Each
issue's plan comment is the brief for its stage. This table is the state of record for the order. A row changes when its pull request merges.

### Ed's answers (2026-12-24)

| Issue | Answer |
| --- | --- |
| [#949](https://github.com/ph-composer/ph-composer-skp/issues/949) | The CAD tag setting lives in the Model, with no office default. The export fix comes first. A mockup is approved before the panel |
| [#740](https://github.com/ph-composer/ph-composer-skp/issues/740) | Deferred to a later session, after BV-S4 to BV-S6 were first authorized the same day. BV-S7 moves to [#967](https://github.com/ph-composer/ph-composer-skp/issues/967) |
| [#797](https://github.com/ph-composer/ph-composer-skp/issues/797) | Wait for Phius. Nothing is built until it answers |
| [#318](https://github.com/ph-composer/ph-composer-skp/issues/318) | The same Model gives the same file, byte for byte |
| [#914](https://github.com/ph-composer/ph-composer-skp/issues/914) | S1 and S2 authorized, the public repository included. STD-1 and STD-2 confirmed. S3 and S4 move to [#968](https://github.com/ph-composer/ph-composer-skp/issues/968) |

### Decided by the conductor, open to Ed's veto

| Issue | Choice |
| --- | --- |
| [#764](https://github.com/ph-composer/ph-composer-skp/issues/764) | Exporter `wufi`, suffix `.wufi.xml`, after METr on the Export tab, with a line saying it is for projects already in certification. A warning says 2024 programs are written as 2021 |
| [#750](https://github.com/ph-composer/ph-composer-skp/issues/750) | Measure again before choosing a fix. The issue's timings predate nine merged performance pull requests |
| [#950](https://github.com/ph-composer/ph-composer-skp/issues/950) | Accept the cost if no user action spends more than 150 ms on the fingerprint at 200 Zones. Otherwise make the full read cheaper. Never rely on observers for it |
| [#791](https://github.com/ph-composer/ph-composer-skp/issues/791) | RI-06 before RI-05 |

### Order

| # | Stage | Issue | State |
| --- | --- | --- | --- |
| 1 | Message after a rollback that cannot be verified | [#904](https://github.com/ph-composer/ph-composer-skp/issues/904) | Merged 2026-12-24, [PR #969](https://github.com/ph-composer/ph-composer-skp/pull/969) |
| 2 | CT-1, export passes by Groups with no record | [#949](https://github.com/ph-composer/ph-composer-skp/issues/949) | Merged 2026-12-24, [PR #970](https://github.com/ph-composer/ph-composer-skp/pull/970); host row CT01 owed |
| 3 | Byte-stable HBJSON | [#318](https://github.com/ph-composer/ph-composer-skp/issues/318) | Merged 2026-12-24, [PR #971](https://github.com/ph-composer/ph-composer-skp/pull/971); host row BE01 owed |
| 4 | WUFI-Passive export | [#764](https://github.com/ph-composer/ph-composer-skp/issues/764) | Merged 2026-12-24, [PR #972](https://github.com/ph-composer/ph-composer-skp/pull/972); rows WX01 and WX02 owed |
| 5 | OE-01, OE-02, OE-03, OE-04 | [#786](https://github.com/ph-composer/ph-composer-skp/issues/786) | Complete and archived 2027-01-01: [PR #973](https://github.com/ph-composer/ph-composer-skp/pull/973), [PR #975](https://github.com/ph-composer/ph-composer-skp/pull/975), [PR #982](https://github.com/ph-composer/ph-composer-skp/pull/982), [PR #1123](https://github.com/ph-composer/ph-composer-skp/pull/1123) (#1122); `OE01` to `OE05` passed ([evidence](../../native-acceptance/evidence/opaque-wall-elements-2027-01-01.md)) |
| 6 | RI-06, then RI-05 up to its host row | [#791](https://github.com/ph-composer/ph-composer-skp/issues/791) | RI-06 merged, [PR #974](https://github.com/ph-composer/ph-composer-skp/pull/974), rows RI03 to RI06 owed; RI-05 next, with the rule that an update keeps a door a door |
| 7 | WC-01 to WC-04 | [#796](https://github.com/ph-composer/ph-composer-skp/issues/796) | WC-01 and WC-02 merged 2026-12-24, [PR #976](https://github.com/ph-composer/ph-composer-skp/pull/976), [PR #984](https://github.com/ph-composer/ph-composer-skp/pull/984); WC-03 is next |
| 8 | BV-S4, BV-S5, BV-S6 | [#740](https://github.com/ph-composer/ph-composer-skp/issues/740) | Deferred by Ed, 2026-12-24. Not part of this run |
| 9 | Schemas, the standards repository, then S2 | [#914](https://github.com/ph-composer/ph-composer-skp/issues/914) | Not started |
| 10 | CT-3, CT-4, from the [approved mockup](cad-tag-exclusion/README.md) | [#949](https://github.com/ph-composer/ph-composer-skp/issues/949) | Not started; CT-2 approved 2026-12-24 |

Beside that order, when the seat or Ed is free:

- Stage 0 of [#750](https://github.com/ph-composer/ph-composer-skp/issues/750), with the [#950](https://github.com/ph-composer/ph-composer-skp/issues/950) measurement, once SketchUp is free.
- One pull request to move the PHX and honeybee-ph pins to their latest releases, before the METr run. It brings the METr and
  WUFI-Passive fixes made since 2.1.3. It does not wait for [#776](https://github.com/ph-composer/ph-composer-skp/issues/776), which is on hold until METr's developers answer.
- The fixture for [#678](https://github.com/ph-composer/ph-composer-skp/issues/678), offline.
- One SketchUp sitting near the end for every owed row: [#785](https://github.com/ph-composer/ph-composer-skp/issues/785), [#792](https://github.com/ph-composer/ph-composer-skp/issues/792), [#791](https://github.com/ph-composer/ph-composer-skp/issues/791), [#796](https://github.com/ph-composer/ph-composer-skp/issues/796), [#764](https://github.com/ph-composer/ph-composer-skp/issues/764), [#318](https://github.com/ph-composer/ph-composer-skp/issues/318), [#949](https://github.com/ph-composer/ph-composer-skp/issues/949).
- One METr run for [#785](https://github.com/ph-composer/ph-composer-skp/issues/785), [#678](https://github.com/ph-composer/ph-composer-skp/issues/678) and [#674](https://github.com/ph-composer/ph-composer-skp/issues/674), then the closing test of [#780](https://github.com/ph-composer/ph-composer-skp/issues/780).

Not in this run: [#776](https://github.com/ph-composer/ph-composer-skp/issues/776) waits for METr, which also keeps [#780](https://github.com/ph-composer/ph-composer-skp/issues/780) open, [#735](https://github.com/ph-composer/ph-composer-skp/issues/735) waits for the SketchUp 2027 purchase, [#797](https://github.com/ph-composer/ph-composer-skp/issues/797) waits for Phius, and [#967](https://github.com/ph-composer/ph-composer-skp/issues/967) and [#968](https://github.com/ph-composer/ph-composer-skp/issues/968) are deferred.

### Rules for this run

- One background subagent per stage through `pr-loop`, in its own worktree, one code stage at a time. Nearly every stage bumps
  `shell/api.rb` and regenerates the guides.
- Stages merge on offline and browser checks. Their SketchUp and METr rows are recorded as owed. RI-05's last commit is the exception.
- No `make ci` in the main checkout while another session holds SketchUp.
- No release until BV-S5 has merged, or Ed decides otherwise. BV-S3 is on `main` and not in 0.2.0a5, and with no screens a native
  copy of the building becomes a hidden, locked version the user cannot reach. [#740](https://github.com/ph-composer/ph-composer-skp/issues/740) is deferred, so a release before it
  resumes needs a way to keep versions out.

### Stopped 2026-12-24

Ed stopped the run once the two stages then in progress had merged. No stage is in progress. What is left, in order: RI-05 ([#791](https://github.com/ph-composer/ph-composer-skp/issues/791)),
WC-03 and WC-04 ([#796](https://github.com/ph-composer/ph-composer-skp/issues/796)), [#914](https://github.com/ph-composer/ph-composer-skp/issues/914), CT-3 and CT-4 ([#949](https://github.com/ph-composer/ph-composer-skp/issues/949)), the [#678](https://github.com/ph-composer/ph-composer-skp/issues/678) fixture, the PHX and honeybee-ph pins, stage 0 of [#750](https://github.com/ph-composer/ph-composer-skp/issues/750)
with [#950](https://github.com/ph-composer/ph-composer-skp/issues/950), then the SketchUp, METr and Windows checks. [#986](https://github.com/ph-composer/ph-composer-skp/issues/986), a Spaces test that failed in some orders, was filed on the way
and is fixed: the test reset opened a session before it restored the features.

### Resume note for the conductor

- Read this section, `.agents/stage-brief.md` and the plan comment on the issue the next stage belongs to. The comment is the brief.
- Open work is what `gh pr list` shows, plus the rows above marked in progress. A stage's worktree is `.claude/worktrees/issue-<n>`.
- Give each stage its own scratch subfolder, name the next free API minor and the files another stage holds, and stack on
  the previous head when its auto-merge is armed.
- After a merge: update the row here, the issue's plan comment and `planning/STATUS.md` from a temporary worktree of `main`,
  then remove the stage's worktree.
